// Assets/Final/Shaders/Final_IceFresnel.shader
//
// 바탕: S20 Blinn-Phong 수업 코드 (N·H 스펙큘러, mainLight 사용 흐름)
// 수업 대비 바꾼 계산:
//   1. Schlick Fresnel: F = F0 + (1-F0)*(1-N·V)^5
//      (수업은 pow(1-N·V, exp) 림 조명 — 프레넬은 물리 기반 반사율 공식으로 다름)
//   2. GlossyEnvironmentReflection 환경 반사 (Reflection Probe 자동 블렌딩)
//      → 비스듬히 볼수록 주변 오브젝트가 얼음 표면에 강하게 비침
//   3. fresnel 가중치로 직접 조명과 환경 반사를 연속 블렌딩
//      (수업엔 없는 계산: direct = lerp(dir, envRefl, F))

Shader "Final/IceFresnel"
{
    Properties
    {
        _BaseColor       ("Ice Tint",             Color)       = (0.72, 0.88, 1.0, 1)
        _BaseMap         ("Albedo",                2D)          = "white" {}
        [Normal]
        _NormalMap       ("Normal Map",            2D)          = "bump" {}
        _NormalStrength  ("Normal Strength",       Range(0,2))  = 0.4
        _Roughness       ("Roughness",             Range(0,1))  = 0.05
        _FresnelF0       ("Fresnel F0",            Range(0,0.2))= 0.04
        _SpecColor       ("Spec Color",            Color)       = (0.9, 0.95, 1.0, 1)
        _Shininess       ("Shininess",             Range(1,512))= 256
        _ShadowTint      ("Shadow Tint",           Color)       = (0.4, 0.55, 0.75, 1)
        _EnvIntensity    ("Env Reflection Intensity", Range(0,2)) = 1.0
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
            #pragma multi_compile _ _REFLECTION_PROBE_BLENDING

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Lighting.hlsl"

            CBUFFER_START(UnityPerMaterial)
                float4 _BaseMap_ST;
                float4 _NormalMap_ST;
                float4 _BaseColor;
                float  _NormalStrength;
                float  _Roughness;
                float  _FresnelF0;
                float4 _SpecColor;
                float  _Shininess;
                float4 _ShadowTint;
                float  _EnvIntensity;
            CBUFFER_END

            TEXTURE2D(_BaseMap);   SAMPLER(sampler_BaseMap);
            TEXTURE2D(_NormalMap); SAMPLER(sampler_NormalMap);

            struct Attributes
            {
                float3 positionOS : POSITION;
                float3 normalOS   : NORMAL;
                float4 tangentOS  : TANGENT;
                float2 uv         : TEXCOORD0;
            };

            struct Varyings
            {
                float4 positionCS  : SV_POSITION;
                float2 uv          : TEXCOORD0;
                float  fogFactor   : TEXCOORD1;
                float3 positionWS  : TEXCOORD2;
                float3 normalWS    : TEXCOORD3;
                float3 tangentWS   : TEXCOORD4;
                float3 bitangentWS : TEXCOORD5;
            };

            // Schlick Fresnel 근사
            // F0: 수직 입사 반사율 (유리·얼음 ≈ 0.04)
            // 수업 림 조명(pow(1-N·V, exp))과 형태는 비슷하지만 F0 오프셋이 붙어
            // 수직 방향에서도 최소 반사율을 보장하는 물리 기반 공식
            float SchlickFresnel(float cosTheta, float F0)
            {
                return F0 + (1.0 - F0) * pow(saturate(1.0 - cosTheta), 5.0);
            }

            Varyings vert(Attributes a)
            {
                Varyings o;
                o.positionWS  = TransformObjectToWorld(a.positionOS);
                o.positionCS  = TransformWorldToHClip(o.positionWS);
                o.fogFactor   = ComputeFogFactor(o.positionCS.z);
                o.uv          = TRANSFORM_TEX(a.uv, _BaseMap);

                VertexNormalInputs vni = GetVertexNormalInputs(a.normalOS, a.tangentOS);
                o.normalWS    = vni.normalWS;
                o.tangentWS   = vni.tangentWS;
                o.bitangentWS = vni.bitangentWS;
                return o;
            }

            float4 frag(Varyings i) : SV_Target
            {
                // ── 텍스처 샘플 ───────────────────────────────────────────
                float3 albedo = SAMPLE_TEXTURE2D(_BaseMap, sampler_BaseMap, i.uv).rgb
                              * _BaseColor.rgb;

                float3 N_ts = UnpackNormalScale(
                    SAMPLE_TEXTURE2D(_NormalMap, sampler_NormalMap, i.uv), _NormalStrength);
                float3x3 TBN = float3x3(normalize(i.tangentWS),
                                         normalize(i.bitangentWS),
                                         normalize(i.normalWS));
                float3 N = normalize(mul(N_ts, TBN));

                float3 V     = normalize(GetCameraPositionWS() - i.positionWS);
                float  NdotV = saturate(dot(N, V));

                // ── Schlick Fresnel ────────────────────────────────────────
                float fresnel = SchlickFresnel(NdotV, _FresnelF0);

                // ── 환경 반사 (Reflection Probe → GlossyEnvironmentReflection)
                float3 R        = reflect(-V, N);
                float2 screenUV = GetNormalizedScreenSpaceUV(i.positionCS);
                float3 envRefl  = GlossyEnvironmentReflection(R, i.positionWS,
                                    _Roughness, 1.0, screenUV) * _EnvIntensity;

                // ── 메인 조명 ─────────────────────────────────────────────
                float4 shadowCoord = TransformWorldToShadowCoord(i.positionWS);
                Light  mainLight   = GetMainLight(shadowCoord);
                float3 L  = mainLight.direction;
                float3 Hm = normalize(L + V);
                float  shad = mainLight.shadowAttenuation;

                float NdotL = saturate(dot(N, L));
                float3 diff = lerp(_ShadowTint.rgb, (float3)1, NdotL * shad) * albedo;
                float  spec = pow(saturate(dot(N, Hm)), _Shininess);

                float3 direct = (diff + _SpecColor.rgb * spec) * mainLight.color;

                // ── 추가 조명 (Forward+ LIGHT_LOOP) ───────────────────────
                InputData inputData = (InputData)0;
                inputData.positionWS = i.positionWS;
                inputData.normalizedScreenSpaceUV = screenUV;

                uint addCount = GetAdditionalLightsCount();
                LIGHT_LOOP_BEGIN(addCount)
                    Light l  = GetAdditionalLight(lightIndex, i.positionWS, half4(1,1,1,1));
                    float3 La = l.direction;
                    float3 Ha = normalize(La + V);
                    float  shadA  = l.shadowAttenuation;
                    float NdotLa  = saturate(dot(N, La));
                    float3 diffA  = lerp(_ShadowTint.rgb, (float3)1, NdotLa * shadA) * albedo;
                    float  specA  = pow(saturate(dot(N, Ha)), _Shininess);
                    direct += (diffA + _SpecColor.rgb * specA) * l.color * l.distanceAttenuation;
                LIGHT_LOOP_END

                // ── Fresnel 블렌딩: 비스듬히 볼수록 반사 강해짐 ────────────
                float3 color = lerp(direct, envRefl, fresnel);

                // 환경광 (SH, 반사율이 낮은 정면 방향에만 적용)
                color += SampleSH(N) * albedo * (1.0 - fresnel);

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
                float4 _BaseMap_ST; float4 _NormalMap_ST;
                float4 _BaseColor; float _NormalStrength; float _Roughness;
                float _FresnelF0; float4 _SpecColor; float _Shininess;
                float4 _ShadowTint; float _EnvIntensity;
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
                float4 _BaseMap_ST; float4 _NormalMap_ST;
                float4 _BaseColor; float _NormalStrength; float _Roughness;
                float _FresnelF0; float4 _SpecColor; float _Shininess;
                float4 _ShadowTint; float _EnvIntensity;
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
                float4 _BaseMap_ST; float4 _NormalMap_ST;
                float4 _BaseColor; float _NormalStrength; float _Roughness;
                float _FresnelF0; float4 _SpecColor; float _Shininess;
                float4 _ShadowTint; float _EnvIntensity;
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
