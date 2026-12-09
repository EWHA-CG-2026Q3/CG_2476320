// Assets/Final/Shaders/Final_SnowGlitter.shader
//
// 바탕: S20 Blinn-Phong 수업 코드 (N·H 스펙큘러, mainLight 사용 흐름)
// 수업 대비 바꾼 계산:
//   1. Half-Lambert wrap 확산광: saturate((N·L + w)/(1+w))
//      결과색 = lerp(_ShadowTint, 1, wrap * shadowAtten) * baseColor
//   2. 약한 Blinn-Phong: _Shininess 8
//   3. 점 반짝이(glitter) + 거리 LOD:
//      lod = log2(max(d, ref) / ref),  d = 카메라 거리
//      L0 = floor(lod), L1 = L0+1
//      density_L = _GlitterDensity / 2^L  (멀수록 셀이 커져 화면 밀도 유지)
//      glitter = lerp( sample(density_L0), sample(density_L1), frac(lod) )
//      d <= ref 이면 lod=0 → 기준 거리 느낌과 완전히 동일
//      조명 판정: step(0, N·L) * shadowAtten (N·L 크기는 반짝이 밝기에 비반영)
//      라이트 색 정규화(밝기 1 기준) → 달빛에서도 반짝이 보임
//   4. 환경광 SampleSH(N) * albedo
//   5. 추가 조명 Forward+ LIGHT_LOOP (청사초롱 포인트 라이트 반짝이 포함)

Shader "Final/SnowGlitter"
{
    Properties
    {
        _BaseColor          ("Base Color",          Color)          = (0.894, 0.925, 0.965, 1)

        [Header(Lighting)]
        _ShadowTint         ("Shadow Tint",         Color)          = (0.365, 0.482, 0.651, 1)
        _WrapAmount         ("Wrap Amount",         Range(0,1))     = 0.4
        _SpecColor          ("Spec Color",          Color)          = (0.11, 0.165, 0.271, 1)
        _Shininess          ("Shininess",           Range(1,256))   = 8

        [Header(Glitter)]
        _GlitterDensity     ("Density (cells/m)",   Float)          = 120
        _GlitterSize        ("Spot Size",           Range(0.01,0.5))= 0.25
        _GlitterThreshold   ("Threshold",           Range(0.9,1.0)) = 0.985
        _GlitterSharpness   ("Sharpness",           Float)          = 300
        _GlitterIntensity   ("Intensity (HDR ok)",  Float)          = 4
        _GlitterRefDistance ("LOD Ref Distance (m)",Float)          = 2.5
        _GlitterFadeDistance("Fade Distance (m)",   Float)          = 60
        [Toggle] _GlitterDebug ("Debug (red dots)", Float)          = 0
    }
    SubShader
    {
        Tags { "RenderType"="Opaque" "RenderPipeline"="UniversalPipeline" }

        // ── ForwardLit ───────────────────────────────────────────────────────
        Pass
        {
            Name "ForwardLit"
            Tags { "LightMode"="UniversalForward" }

            HLSLPROGRAM
            #pragma vertex vert
            #pragma fragment frag
            #pragma multi_compile _ _MAIN_LIGHT_SHADOWS _MAIN_LIGHT_SHADOWS_CASCADE _MAIN_LIGHT_SHADOWS_SCREEN
            #pragma multi_compile_fragment _ _SHADOWS_SOFT
            #pragma multi_compile _ _ADDITIONAL_LIGHTS_VERTEX _ADDITIONAL_LIGHTS
            #pragma multi_compile _ _CLUSTER_LIGHT_LOOP
            #pragma multi_compile_fragment _ _ADDITIONAL_LIGHT_SHADOWS
            #pragma multi_compile_fog

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Lighting.hlsl"

            CBUFFER_START(UnityPerMaterial)
                float4 _BaseColor;
                float4 _ShadowTint;
                float  _WrapAmount;
                float4 _SpecColor;
                float  _Shininess;
                float  _GlitterDensity;
                float  _GlitterSize;
                float  _GlitterThreshold;
                float  _GlitterSharpness;
                float  _GlitterIntensity;
                float  _GlitterRefDistance;
                float  _GlitterFadeDistance;
                float  _GlitterDebug;
            CBUFFER_END

            struct Attributes { float3 positionOS : POSITION; float3 normalOS : NORMAL; };
            struct Varyings
            {
                float4 positionCS : SV_POSITION;
                float  fogFactor  : TEXCOORD0;
                float3 positionWS : TEXCOORD1;
                float3 normalWS   : TEXCOORD2;
            };

            // ── 해시 ─────────────────────────────────────────────────────────
            float3 Hash33(float3 p)
            {
                p  = frac(p * float3(443.897, 441.423, 437.195));
                p += dot(p, p.yxz + 19.19);
                return frac((p.xxy + p.yxx) * p.zyx);
            }

            // ── 조명 ─────────────────────────────────────────────────────────
            float3 HalfLambertDiff(float3 N, float3 L, float shadow,
                                    float3 base, float3 tint, float wrap)
            {
                float ww = saturate((dot(N, L) + wrap) / (1.0 + wrap));
                return lerp(tint, (float3)1, ww * shadow) * base;
            }

            float GlitterDot(float3 cf, float3 sp, float sz, float3 sd, float3 H,
                              float thr, float sharp, float intensity, float fade, float snl)
            {
                float inside = step(length(cf - sp), sz);
                float s      = saturate(dot(sd, H));
                return inside * step(thr, s) * pow(s, sharp) * intensity * fade * snl;
            }

            // 주어진 density로 반짝이 계산 (LOD 각 단계에서 호출)
            float SampleGlitter(float3 posWS, float density, float3 H,
                                  float sz, float thr, float sharp, float intensity,
                                  float fade, float snl)
            {
                float3 cellId   = floor(posWS * density);
                float3 cellFrac = frac(posWS * density);
                float3 spotPos  = Hash33(cellId);
                float3 spotDir  = normalize(Hash33(cellId + float3(7.3, 11.1, 13.7)) * 2.0 - 1.0);
                return GlitterDot(cellFrac, spotPos, sz, spotDir, H,
                                   thr, sharp, intensity, fade, snl);
            }

            Varyings vert(Attributes a)
            {
                Varyings o;
                o.positionWS = TransformObjectToWorld(a.positionOS);
                o.positionCS = TransformWorldToHClip(o.positionWS);
                o.fogFactor  = ComputeFogFactor(o.positionCS.z);
                o.normalWS   = TransformObjectToWorldNormal(a.normalOS);
                return o;
            }

            float4 frag(Varyings i) : SV_Target
            {
                float3 N      = normalize(i.normalWS);
                float3 V      = normalize(GetCameraPositionWS() - i.positionWS);
                float3 albedo = _BaseColor.rgb;

                // ── 거리 LOD 준비 ─────────────────────────────────────────
                // d <= ref: lod=0 → L0=0, blend=0 → density_L0=density (기준 느낌과 동일)
                float d        = length(GetCameraPositionWS() - i.positionWS);
                float lod      = log2(max(d, _GlitterRefDistance) / _GlitterRefDistance);
                float L0       = floor(lod);
                float blend    = frac(lod);
                float densL0   = _GlitterDensity * exp2(-L0);
                float densL1   = densL0 * 0.5;
                float glitFade = saturate(1.0 - d / _GlitterFadeDistance);

                // ── 메인 조명 ─────────────────────────────────────────────
                float4 shadowCoord = TransformWorldToShadowCoord(i.positionWS);
                Light  mainLight   = GetMainLight(shadowCoord);
                float3 Lm    = mainLight.direction;
                float3 Hm    = normalize(Lm + V);
                float  shadM = mainLight.shadowAttenuation;
                float3 lightColM = normalize(mainLight.color.rgb + 1e-4);

                // ── 디버그: L0 density 기준 threshold 통과 점을 빨간색으로
                UNITY_BRANCH
                if (_GlitterDebug > 0.5)
                {
                    float3 dbgId   = floor(i.positionWS * densL0);
                    float3 dbgFrac = frac(i.positionWS  * densL0);
                    float3 dbgPos  = Hash33(dbgId);
                    float3 dbgDir  = normalize(Hash33(dbgId + float3(7.3,11.1,13.7)) * 2.0 - 1.0);
                    float dbgHit = step(length(dbgFrac - dbgPos), _GlitterSize)
                                 * step(_GlitterThreshold, saturate(dot(dbgDir, Hm)));
                    if (dbgHit > 0.5) return float4(1, 0, 0, 1);
                }

                float snlM = step(0.0, dot(N, Lm)) * shadM;

                float3 diffM = HalfLambertDiff(N, Lm, shadM, albedo, _ShadowTint.rgb, _WrapAmount);
                float  specM = pow(saturate(dot(N, Hm)), _Shininess);

                // 반짝이 LOD: L0, L1 에서 계산 후 blend
                float glitM = lerp(
                    SampleGlitter(i.positionWS, densL0, Hm, _GlitterSize, _GlitterThreshold,
                                   _GlitterSharpness, _GlitterIntensity, glitFade, snlM),
                    SampleGlitter(i.positionWS, densL1, Hm, _GlitterSize, _GlitterThreshold,
                                   _GlitterSharpness, _GlitterIntensity, glitFade, snlM),
                    blend);

                float3 color = (diffM + _SpecColor.rgb * specM) * mainLight.color
                             + (float3)glitM * lightColM;

                // ── 추가 조명 (Forward+ LIGHT_LOOP) ───────────────────────
                InputData inputData = (InputData)0;
                inputData.positionWS = i.positionWS;
                inputData.normalizedScreenSpaceUV = GetNormalizedScreenSpaceUV(i.positionCS);

                uint addCount = GetAdditionalLightsCount();
                LIGHT_LOOP_BEGIN(addCount)
                    Light l  = GetAdditionalLight(lightIndex, i.positionWS, half4(1,1,1,1));
                    float3 La = l.direction;
                    float3 Ha = normalize(La + V);
                    float  shadA = l.shadowAttenuation;
                    float  distA = l.distanceAttenuation;
                    float3 lightColA = normalize(l.color.rgb + 1e-4);

                    float  snlA  = step(0.0, dot(N, La)) * shadA;
                    float3 diffA = HalfLambertDiff(N, La, shadA, albedo, _ShadowTint.rgb, _WrapAmount);
                    float  specA = pow(saturate(dot(N, Ha)), _Shininess);
                    float  glitA = lerp(
                        SampleGlitter(i.positionWS, densL0, Ha, _GlitterSize, _GlitterThreshold,
                                       _GlitterSharpness, _GlitterIntensity, glitFade, snlA),
                        SampleGlitter(i.positionWS, densL1, Ha, _GlitterSize, _GlitterThreshold,
                                       _GlitterSharpness, _GlitterIntensity, glitFade, snlA),
                        blend);
                    color += (diffA + _SpecColor.rgb * specA) * l.color * distA
                           + (float3)glitA * lightColA * distA;
                LIGHT_LOOP_END

                // ── 환경광 (SH 라이트 프로브) ──────────────────────────────
                color += SampleSH(N) * albedo;

                return float4(MixFog(color, i.fogFactor), 1);
            }
            ENDHLSL
        }

        // ── ShadowCaster ─────────────────────────────────────────────────────
        Pass
        {
            Name "ShadowCaster"
            Tags { "LightMode"="ShadowCaster" }
            ColorMask 0
            HLSLPROGRAM
            #pragma vertex vertSC
            #pragma fragment fragSC
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Shadows.hlsl"
            CBUFFER_START(UnityPerMaterial)
                float4 _BaseColor; float4 _ShadowTint; float _WrapAmount;
                float4 _SpecColor; float _Shininess;
                float _GlitterDensity; float _GlitterSize; float _GlitterThreshold;
                float _GlitterSharpness; float _GlitterIntensity;
                float _GlitterRefDistance; float _GlitterFadeDistance; float _GlitterDebug;
            CBUFFER_END
            float3 _LightDirection;
            float4 vertSC(float3 p:POSITION, float3 n:NORMAL):SV_POSITION
            {
                float3 pw=TransformObjectToWorld(p);
                float3 nw=TransformObjectToWorldNormal(n);
                return TransformWorldToHClip(ApplyShadowBias(pw,nw,_LightDirection));
            }
            half4 fragSC():SV_Target{return 0;}
            ENDHLSL
        }

        // ── DepthOnly ────────────────────────────────────────────────────────
        Pass
        {
            Name "DepthOnly"
            Tags { "LightMode"="DepthOnly" }
            ColorMask R
            ZWrite On
            HLSLPROGRAM
            #pragma vertex vertDO
            #pragma fragment fragDO
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            CBUFFER_START(UnityPerMaterial)
                float4 _BaseColor; float4 _ShadowTint; float _WrapAmount;
                float4 _SpecColor; float _Shininess;
                float _GlitterDensity; float _GlitterSize; float _GlitterThreshold;
                float _GlitterSharpness; float _GlitterIntensity;
                float _GlitterRefDistance; float _GlitterFadeDistance; float _GlitterDebug;
            CBUFFER_END
            float4 vertDO(float3 p:POSITION):SV_POSITION{return TransformObjectToHClip(p);}
            half fragDO():SV_Target{return 0;}
            ENDHLSL
        }

        // ── DepthNormals ─────────────────────────────────────────────────────
        Pass
        {
            Name "DepthNormals"
            Tags { "LightMode"="DepthNormals" }
            HLSLPROGRAM
            #pragma vertex vertDN
            #pragma fragment fragDN
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            CBUFFER_START(UnityPerMaterial)
                float4 _BaseColor; float4 _ShadowTint; float _WrapAmount;
                float4 _SpecColor; float _Shininess;
                float _GlitterDensity; float _GlitterSize; float _GlitterThreshold;
                float _GlitterSharpness; float _GlitterIntensity;
                float _GlitterRefDistance; float _GlitterFadeDistance; float _GlitterDebug;
            CBUFFER_END
            struct v2fDN{float4 p:SV_POSITION;float3 n:TEXCOORD0;};
            v2fDN vertDN(float3 p:POSITION,float3 n:NORMAL)
            {v2fDN o;o.p=TransformObjectToHClip(p);o.n=TransformObjectToWorldNormal(n);return o;}
            float4 fragDN(v2fDN i):SV_Target
            {return float4(normalize(i.n)*0.5+0.5,0);}
            ENDHLSL
        }
    }
}
