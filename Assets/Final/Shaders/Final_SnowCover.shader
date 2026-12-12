// Mid_SnowCover 복사, DoF·데칼용 DepthOnly/DepthNormals 패스 추가
Shader "CG/Final_SnowCover"
{
    Properties
    {
        _BaseMap        ("Base Map", 2D) = "white" {}
        _BaseColor      ("Base Color", Color) = (1,1,1,1)
        _SnowColor      ("Snow Color", Color) = (0.88, 0.92, 1.0, 1)
        _SnowLevel      ("Snow Level", Range(0,1)) = 0.6
        _SnowBlend      ("Snow Blend", Range(0.01,0.5)) = 0.15
        _SnowAmount     ("Snow Amount", Range(0,1)) = 1.0
        _Smoothness     ("Smoothness", Range(0,1)) = 0.5
        _SnowSmoothness ("Snow Smoothness", Range(0,1)) = 0.7

        _CoverMin       ("Cover Min (XZ)", Vector) = (0,0,0,0)
        _CoverMax       ("Cover Max (XZ)", Vector) = (0,0,0,0)
        _CoverSoftness  ("Cover Softness (m)", Float) = 0.3
        _CoverInset     ("Cover Inset (m)", Float) = 0.2
        _UseCoverMask   ("Use Cover Mask", Float) = 0

        _InteriorGlowColor   ("실내광 밝은 색",  Color) = (0.627, 0.353, 0.208, 1)
        _InteriorShadeColor  ("실내광 그늘 색",  Color) = (0.431, 0.184, 0.180, 1)
        _InteriorGlowStrength("실내광 세기", Range(0,2)) = 1.0
        _InteriorCenter      ("실내 중심 (World)", Vector) = (0,2,1.68,0)
        _InteriorFloorY      ("실내 바닥 Y", Float) = 0.3
        _InteriorCeilY       ("실내 천장 Y", Float) = 4.09
        _UseInteriorGlow     ("실내광 사용", Float) = 0
        _PointLightGain      ("Warm Light Gain (눈 위)", Range(0,10)) = 1.0
    }
    SubShader
    {
        Tags { "RenderType"="Opaque" "RenderPipeline"="UniversalPipeline" }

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

            TEXTURE2D(_BaseMap); SAMPLER(sampler_BaseMap);
            float4 _BaseMap_ST;
            float4 _BaseColor, _SnowColor;
            float  _SnowLevel, _SnowBlend, _SnowAmount;
            float  _Smoothness, _SnowSmoothness;
            float4 _CoverMin, _CoverMax;
            float  _CoverSoftness, _CoverInset, _UseCoverMask;
            float4 _InteriorGlowColor, _InteriorShadeColor, _InteriorCenter;
            float  _InteriorGlowStrength, _InteriorFloorY, _InteriorCeilY, _UseInteriorGlow;
            float  _PointLightGain;

            struct v2f
            {
                float4 positionCS  : SV_POSITION;
                float2 uv          : TEXCOORD0;
                float3 normalWS    : TEXCOORD1;
                float3 positionWS  : TEXCOORD2;
                float  fogFactor   : TEXCOORD3;
            };

            v2f vert(float3 posOS : POSITION, float3 normalOS : NORMAL, float2 uv : TEXCOORD0)
            {
                v2f o;
                float3 posWS    = TransformObjectToWorld(posOS);
                o.positionCS    = TransformWorldToHClip(posWS);
                o.positionWS    = posWS;
                o.normalWS      = TransformObjectToWorldNormal(normalOS);
                o.uv            = TRANSFORM_TEX(uv, _BaseMap);
                o.fogFactor     = ComputeFogFactor(o.positionCS.z);
                return o;
            }

            float4 frag(v2f i) : SV_Target
            {
                float3 N        = normalize(i.normalWS);
                float  ndotUp   = dot(N, float3(0,1,0));
                float  snowMask = smoothstep(_SnowLevel, _SnowLevel + _SnowBlend, ndotUp) * _SnowAmount;

                float2 posXZ    = i.positionWS.xz;
                float2 rMin     = _CoverMin.xy + _CoverInset;
                float2 rMax     = _CoverMax.xy - _CoverInset;
                float2 insideXZ = smoothstep(rMin - _CoverSoftness, rMin, posXZ)
                                * (1 - smoothstep(rMax, rMax + _CoverSoftness, posXZ));
                float  inside   = insideXZ.x * insideXZ.y;
                snowMask *= lerp(1, 1 - inside, _UseCoverMask);

                float4 baseTex = SAMPLE_TEXTURE2D(_BaseMap, sampler_BaseMap, i.uv);
                float3 baseCol = baseTex.rgb * _BaseColor.rgb;

                float4 shadowCoord = TransformWorldToShadowCoord(i.positionWS);
                Light  mainLight   = GetMainLight(shadowCoord);
                float  ndl    = saturate(dot(N, mainLight.direction)) * mainLight.shadowAttenuation;
                float3 ambient     = SampleSH(N);
                InputData inputData;
                inputData.positionWS = i.positionWS;
                inputData.normalizedScreenSpaceUV = GetNormalizedScreenSpaceUV(i.positionCS);
                float3 addLight = 0;
                uint   addCount = GetAdditionalLightsCount();
                LIGHT_LOOP_BEGIN(addCount)
                    Light l = GetAdditionalLight(lightIndex, i.positionWS, half4(1,1,1,1));
                    addLight += l.color * saturate(dot(N, l.direction))
                              * l.distanceAttenuation * l.shadowAttenuation;
                LIGHT_LOOP_END
                float3 baseLighting = ambient + mainLight.color * ndl;
                float3 litBase = baseCol * (baseLighting + addLight);
                float3 litSnow = _SnowColor.rgb * max(baseLighting, float3(0.25, 0.28, 0.35));
                float3 lit     = lerp(litBase, litSnow, snowMask);
                lit += addLight * snowMask * _PointLightGain;

                if (_UseInteriorGlow > 0.5)
                {
                    float3 toCenter  = normalize(_InteriorCenter.xyz - i.positionWS);
                    float  intFacing = saturate(dot(N, toCenter));
                    float  h         = saturate((i.positionWS.y - _InteriorFloorY)
                                     / (_InteriorCeilY - _InteriorFloorY));
                    float3 warm = lerp(_InteriorShadeColor.rgb, _InteriorGlowColor.rgb,
                                       lerp(0.4, 1.0, h) * intFacing);
                    lit += baseTex.rgb * warm * inside * _InteriorGlowStrength;
                }

                return float4(MixFog(lit, i.fogFactor), 1);
            }
            ENDHLSL
        }

        Pass
        {
            Name "ShadowCaster"
            Tags { "LightMode"="ShadowCaster" }
            ColorMask 0

            HLSLPROGRAM
            #pragma vertex vertShadow
            #pragma fragment fragShadow
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Shadows.hlsl"

            float3 _LightDirection;

            float4 vertShadow(float3 posOS : POSITION, float3 normalOS : NORMAL) : SV_POSITION
            {
                float3 posWS    = TransformObjectToWorld(posOS);
                float3 normalWS = TransformObjectToWorldNormal(normalOS);
                return TransformWorldToHClip(ApplyShadowBias(posWS, normalWS, _LightDirection));
            }
            half4 fragShadow() : SV_Target { return 0; }
            ENDHLSL
        }

        Pass
        {
            Name "DepthOnly"
            Tags { "LightMode"="DepthOnly" }
            ColorMask 0
            ZWrite On

            HLSLPROGRAM
            #pragma vertex vertDepth
            #pragma fragment fragDepth
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"

            float4 vertDepth(float3 posOS : POSITION) : SV_POSITION
            {
                return TransformObjectToHClip(posOS);
            }
            half4 fragDepth() : SV_Target { return 0; }
            ENDHLSL
        }

        Pass
        {
            Name "DepthNormals"
            Tags { "LightMode"="DepthNormals" }
            ZWrite On

            HLSLPROGRAM
            #pragma vertex vertDN
            #pragma fragment fragDN
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"

            struct v2fDN { float4 posCS : SV_POSITION; float3 normalWS : TEXCOORD0; };

            v2fDN vertDN(float3 posOS : POSITION, float3 normalOS : NORMAL)
            {
                v2fDN o;
                o.posCS    = TransformObjectToHClip(posOS);
                o.normalWS = TransformObjectToWorldNormal(normalOS);
                return o;
            }
            float4 fragDN(v2fDN i) : SV_Target
            {
                return float4(normalize(i.normalWS) * 0.5 + 0.5, 0);
            }
            ENDHLSL
        }
    }
}
