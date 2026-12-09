// Assets/Final/Shaders/Final_SnowGlitter.shader
//
// 바탕: S20 Blinn-Phong 수업 코드 (N·H 스펙큘러, mainLight 사용 흐름)
// 수업 대비 바꾼 계산:
//   1. Half-Lambert wrap 확산광: saturate((N·L + w)/(1+w))
//      결과색 = lerp(_ShadowTint, 1, wrap * shadowAtten) * baseColor
//      (수업은 max(0,N·L) Lambertian + ambient; 뒷면까지 연하게 받으며 그림자 색 보간)
//   2. 약한 Blinn-Phong: _Shininess 12 (무광 눈 느낌; 수업 128보다 훨씬 낮음)
//   3. 트라이플래너 UV: positionWS * _TriplanarScale 로 3축 샘플 후 |N| 가중치로 블렌딩
//      → UV 이음매 없이 모든 방향 면에 텍스처 적용 (수업엔 없는 계산)
//   4. 3D value noise 2옥타브 fBm 법선 흔들기 (전방 차분 그레이디언트 → 접선 평면 성분 더하기)
//   5. Height map으로 하위 음영: baseColor *= lerp(1, height, _HeightStrength)
//   6. 림 조명: pow(1 - N·V, _RimPower) * _RimColor * _RimIntensity
//   7. 원형 점 반짝이: 칸마다 무작위 위치 p, frac(posWS * density) 와 p의 거리 < _GlitterSize 일 때만
//      dot(g, H) > _GlitterThreshold → 반짝임 / N·L 그림자 감쇠 적용
//   8. 추가 조명 Forward+ LIGHT_LOOP_BEGIN/END

Shader "Final/SnowGlitter"
{
    Properties
    {
        _BaseMap            ("Albedo (Snow)",       2D) = "white" {}
        _BaseColor          ("Base Tint",         Color) = (0.894, 0.925, 0.965, 1)
        [Normal]
        _NormalMap          ("Normal Map",          2D) = "bump" {}
        _NormalStrength     ("Normal Strength",  Range(0,2)) = 1.0
        _OcclusionMap       ("AO Map",              2D) = "white" {}
        _HeightMap          ("Height Map",          2D) = "white" {}
        _HeightStrength     ("Height Strength",  Range(0,1)) = 0.3
        _TriplanarScale     ("Triplanar Scale",    Float) = 1.5

        [Header(Lighting)]
        _ShadowTint         ("Shadow Tint",       Color) = (0.365, 0.482, 0.651, 1)
        _WrapAmount         ("Wrap Amount",      Range(0,1)) = 0.6
        [HDR] _SpecColor    ("Spec Color",        Color) = (0.412, 0.529, 0.706, 1)
        _Shininess          ("Shininess",        Range(1,256)) = 12

        [Header(Rim)]
        _RimColor           ("Rim Color",         Color) = (0.498, 0.627, 0.788, 1)
        _RimPower           ("Rim Power",        Range(0.5,8)) = 3.0
        _RimIntensity       ("Rim Intensity",    Range(0,2)) = 0.4

        [Header(Surface Noise Bump)]
        _BumpScale          ("Bump Scale (freq)",  Float) = 6.0
        _BumpStrength       ("Bump Strength",    Range(0,0.5)) = 0.1

        [Header(Glitter)]
        _GlitterDensity     ("Density (cells/m)",  Float) = 400
        _GlitterSize        ("Spot Size",        Range(0.01,0.5)) = 0.15
        _GlitterThreshold   ("Threshold",        Range(0.9,1.0)) = 0.995
        _GlitterSharpness   ("Sharpness",          Float) = 300
        _GlitterIntensity   ("Intensity",          Float) = 2
        _GlitterFadeDistance("Fade Distance (m)",  Float) = 15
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
                float4 _BaseMap_ST;
                float4 _NormalMap_ST;
                float4 _OcclusionMap_ST;
                float4 _HeightMap_ST;
                float4 _BaseColor;
                float  _NormalStrength;
                float  _HeightStrength;
                float  _TriplanarScale;
                float4 _ShadowTint;
                float  _WrapAmount;
                float4 _SpecColor;
                float  _Shininess;
                float4 _RimColor;
                float  _RimPower;
                float  _RimIntensity;
                float  _BumpScale;
                float  _BumpStrength;
                float  _GlitterDensity;
                float  _GlitterSize;
                float  _GlitterThreshold;
                float  _GlitterSharpness;
                float  _GlitterIntensity;
                float  _GlitterFadeDistance;
            CBUFFER_END

            TEXTURE2D(_BaseMap);      SAMPLER(sampler_BaseMap);
            TEXTURE2D(_NormalMap);    SAMPLER(sampler_NormalMap);
            TEXTURE2D(_OcclusionMap); SAMPLER(sampler_OcclusionMap);
            TEXTURE2D(_HeightMap);    SAMPLER(sampler_HeightMap);

            struct Attributes
            {
                float3 positionOS : POSITION;
                float3 normalOS   : NORMAL;
            };

            struct Varyings
            {
                float4 positionCS : SV_POSITION;
                float  fogFactor  : TEXCOORD0;
                float3 positionWS : TEXCOORD1;
                float3 normalWS   : TEXCOORD2;
            };

            // ── 해시 ─────────────────────────────────────────────────────────
            float Hash1(float n)   { return frac(sin(n) * 43758.5453); }
            float3 Hash33(float3 p)
            {
                p  = frac(p * float3(443.897, 441.423, 437.195));
                p += dot(p, p.yxz + 19.19);
                return frac((p.xxy + p.yxx) * p.zyx);
            }

            // ── Value Noise 3D + fBm2 ────────────────────────────────────────
            float ValueNoise(float3 p)
            {
                float3 i = floor(p);
                float3 f = frac(p);
                float3 u = f * f * (3.0 - 2.0 * f);
                float  n = i.x + i.y * 57.0 + 113.0 * i.z;
                return lerp(
                    lerp(lerp(Hash1(n+  0),Hash1(n+  1),u.x),lerp(Hash1(n+ 57),Hash1(n+ 58),u.x),u.y),
                    lerp(lerp(Hash1(n+113),Hash1(n+114),u.x),lerp(Hash1(n+170),Hash1(n+171),u.x),u.y),u.z);
            }
            float FBm2(float3 p)
            { return ValueNoise(p)*0.6 + ValueNoise(p*2.0 + float3(100,100,100))*0.4; }

            // ── 트라이플래너 블렌드 가중치 ───────────────────────────────────
            float3 TriWeights(float3 N)
            {
                float3 w = max(abs(N) - 0.2, 0);
                w = w * w * w * w;
                return w / (w.x + w.y + w.z + 1e-5);
            }

            // 트라이플래너 단일 채널 샘플
            float TriSampleR(TEXTURE2D_PARAM(tex, samp), float3 posWS, float3 w, float scale)
            {
                return SAMPLE_TEXTURE2D(tex, samp, posWS.zy * scale).r * w.x
                     + SAMPLE_TEXTURE2D(tex, samp, posWS.xz * scale).r * w.y
                     + SAMPLE_TEXTURE2D(tex, samp, posWS.xy * scale).r * w.z;
            }

            // 트라이플래너 RGB 샘플
            float3 TriSampleRGB(TEXTURE2D_PARAM(tex, samp), float3 posWS, float3 w, float scale)
            {
                return SAMPLE_TEXTURE2D(tex, samp, posWS.zy * scale).rgb * w.x
                     + SAMPLE_TEXTURE2D(tex, samp, posWS.xz * scale).rgb * w.y
                     + SAMPLE_TEXTURE2D(tex, samp, posWS.xy * scale).rgb * w.z;
            }

            // 트라이플래너 법선 (각 평면 샘플을 월드 공간으로 회전 후 블렌딩)
            float3 TriNormal(TEXTURE2D_PARAM(tex, samp), float3 posWS,
                              float3 N_geo, float3 w, float scale, float str)
            {
                float3 nX = UnpackNormalScale(SAMPLE_TEXTURE2D(tex, samp, posWS.zy * scale), str);
                float3 nY = UnpackNormalScale(SAMPLE_TEXTURE2D(tex, samp, posWS.xz * scale), str);
                float3 nZ = UnpackNormalScale(SAMPLE_TEXTURE2D(tex, samp, posWS.xy * scale), str);
                // 각 평면의 접선 공간 → 월드 공간 스위즐 + 면 방향 부호
                float3 wNX = float3(nX.z, nX.y, nX.x) * float3(sign(N_geo.x + 1e-4), 1, 1);
                float3 wNY = float3(nY.x, nY.z, nY.y) * float3(1, sign(N_geo.y + 1e-4), 1);
                float3 wNZ = float3(nZ.x, nZ.y, nZ.z) * float3(1, 1, sign(N_geo.z + 1e-4));
                return normalize(wNX * w.x + wNY * w.y + wNZ * w.z);
            }

            // ── 조명 계산 ────────────────────────────────────────────────────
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
                float3 N_geo = normalize(i.normalWS);  // 기하 법선 (가중치용)
                float3 w     = TriWeights(N_geo);
                float  scale = _TriplanarScale;

                // ── 트라이플래너 텍스처 샘플 ──────────────────────────────
                float3 albedo  = TriSampleRGB(_BaseMap,     sampler_BaseMap,     i.positionWS, w, scale)
                               * _BaseColor.rgb;
                float3 N_tex   = TriNormal(_NormalMap, sampler_NormalMap,
                                            i.positionWS, N_geo, w, scale, _NormalStrength);
                float  ao      = TriSampleR(_OcclusionMap, sampler_OcclusionMap, i.positionWS, w, scale);
                float  height  = TriSampleR(_HeightMap,    sampler_HeightMap,    i.positionWS, w, scale);

                // ── 법선: NormalMap + noise fBm 범프 ──────────────────────
                float3 N = N_tex;
                // 3D value noise 2옥타브 → 전방 차분 그레이디언트 → 접선 평면 성분 더하기
                float3 bp  = i.positionWS * _BumpScale;
                float  eps = 0.3;
                float  h0  = FBm2(bp);
                float3 ng  = float3(FBm2(bp + float3(eps,0,0)) - h0,
                                    FBm2(bp + float3(0,eps,0)) - h0,
                                    FBm2(bp + float3(0,0,eps)) - h0);
                ng -= N * dot(ng, N);  // 접선 평면만
                N = normalize(N + ng * _BumpStrength);

                // Height 기반 하위 음영 (낮은 부분 어둡게)
                float3 baseColor = albedo * ao * lerp(1.0, height, _HeightStrength);

                float3 V = normalize(GetCameraPositionWS() - i.positionWS);

                // ── 반짝이 준비 ───────────────────────────────────────────
                float3 cellId   = floor(i.positionWS * _GlitterDensity);
                float3 cellFrac = frac(i.positionWS  * _GlitterDensity);
                float3 spotPos  = Hash33(cellId);
                float3 spotDir  = normalize(Hash33(cellId + float3(7.3,11.1,13.7)) * 2.0 - 1.0);
                float  camDist  = length(GetCameraPositionWS() - i.positionWS);
                float  glitFade = saturate(1.0 - camDist / _GlitterFadeDistance);

                // ── 메인 조명 ──────────────────────────────────────────────
                float4 shadowCoord = TransformWorldToShadowCoord(i.positionWS);
                Light  mainLight   = GetMainLight(shadowCoord);
                float3 Lm   = mainLight.direction;
                float3 Hm   = normalize(Lm + V);
                float  shadM = mainLight.shadowAttenuation;

                float3 diffM = HalfLambertDiff(N, Lm, shadM,
                                                baseColor, _ShadowTint.rgb, _WrapAmount);
                float  specM = pow(saturate(dot(N, Hm)), _Shininess);
                float  glitM = GlitterDot(cellFrac, spotPos, _GlitterSize, spotDir, Hm,
                                          _GlitterThreshold, _GlitterSharpness,
                                          _GlitterIntensity, glitFade,
                                          shadM * saturate(dot(N, Lm)));
                float3 color = (diffM + _SpecColor.rgb * specM + glitM) * mainLight.color;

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

                    float3 diffA = HalfLambertDiff(N, La, shadA,
                                                    baseColor, _ShadowTint.rgb, _WrapAmount);
                    float  specA = pow(saturate(dot(N, Ha)), _Shininess);
                    float  glitA = GlitterDot(cellFrac, spotPos, _GlitterSize, spotDir, Ha,
                                              _GlitterThreshold, _GlitterSharpness,
                                              _GlitterIntensity, glitFade,
                                              shadA * saturate(dot(N, La)));
                    color += (diffA + _SpecColor.rgb * specA + glitA)
                           * l.color * l.distanceAttenuation;
                LIGHT_LOOP_END

                // ── 환경광 (SH 라이트 프로브) ──────────────────────────────
                color += SampleSH(N) * albedo * ao;

                // ── 림 조명 ────────────────────────────────────────────────
                float rim = pow(1.0 - saturate(dot(N, V)), _RimPower);
                color += rim * _RimColor.rgb * _RimIntensity;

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
                float4 _BaseMap_ST; float4 _NormalMap_ST; float4 _OcclusionMap_ST; float4 _HeightMap_ST;
                float4 _BaseColor; float _NormalStrength; float _HeightStrength; float _TriplanarScale;
                float4 _ShadowTint; float _WrapAmount; float4 _SpecColor; float _Shininess;
                float4 _RimColor; float _RimPower; float _RimIntensity;
                float _BumpScale; float _BumpStrength;
                float _GlitterDensity; float _GlitterSize; float _GlitterThreshold;
                float _GlitterSharpness; float _GlitterIntensity; float _GlitterFadeDistance;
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
                float4 _BaseMap_ST; float4 _NormalMap_ST; float4 _OcclusionMap_ST; float4 _HeightMap_ST;
                float4 _BaseColor; float _NormalStrength; float _HeightStrength; float _TriplanarScale;
                float4 _ShadowTint; float _WrapAmount; float4 _SpecColor; float _Shininess;
                float4 _RimColor; float _RimPower; float _RimIntensity;
                float _BumpScale; float _BumpStrength;
                float _GlitterDensity; float _GlitterSize; float _GlitterThreshold;
                float _GlitterSharpness; float _GlitterIntensity; float _GlitterFadeDistance;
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
                float4 _BaseMap_ST; float4 _NormalMap_ST; float4 _OcclusionMap_ST; float4 _HeightMap_ST;
                float4 _BaseColor; float _NormalStrength; float _HeightStrength; float _TriplanarScale;
                float4 _ShadowTint; float _WrapAmount; float4 _SpecColor; float _Shininess;
                float4 _RimColor; float _RimPower; float _RimIntensity;
                float _BumpScale; float _BumpStrength;
                float _GlitterDensity; float _GlitterSize; float _GlitterThreshold;
                float _GlitterSharpness; float _GlitterIntensity; float _GlitterFadeDistance;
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
