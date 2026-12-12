// Mid_SnowTexture 복사, DoF·데칼용 DepthOnly/DepthNormals 패스 추가
Shader "CG/Final_SnowTexture"
{
    Properties
    {
        _BaseColor      ("Base Color", Color) = (0.88, 0.92, 1.0, 1)
        _DetailMap      ("Detail Map", 2D) = "white" {}
        _Tiling         ("Tiling", Float) = 8
        _DetailStrength ("Detail Strength", Range(0,1)) = 0.3
        _ShadowColor    ("Shadow Color", Color) = (0.21, 0.42, 0.66, 1)
        _ShadowStrength ("Shadow Strength", Range(0,1)) = 1.0
        _PointLightGain ("Point Light Gain", Range(0,10)) = 1.0
        _WarmLightTint  ("Warm Light Tint", Color) = (1,1,1,1)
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

            float4    _BaseColor;
            sampler2D _DetailMap;
            float     _Tiling;
            float     _DetailStrength;
            float4    _ShadowColor;
            float     _ShadowStrength;
            float     _PointLightGain;
            float4    _WarmLightTint;

            struct v2f
            {
                float4 positionCS : SV_POSITION;
                float2 uv         : TEXCOORD0;
                float  fogFactor  : TEXCOORD1;
                float3 positionWS : TEXCOORD2;
            };

            v2f vert(float3 positionOS : POSITION, float2 uv : TEXCOORD0)
            {
                v2f o;
                float3 posWS  = TransformObjectToWorld(positionOS);
                o.positionCS  = TransformWorldToHClip(posWS);
                o.positionWS  = posWS;
                o.uv          = uv;
                o.fogFactor   = ComputeFogFactor(o.positionCS.z);
                return o;
            }

            float4 frag(v2f i) : SV_Target
            {
                float  detail = tex2D(_DetailMap, i.uv * _Tiling).r;
                float3 col    = _BaseColor.rgb * lerp(1, detail, _DetailStrength);

                float4 shadowCoord = TransformWorldToShadowCoord(i.positionWS);
                float  shadow      = MainLightRealtimeShadow(shadowCoord);
                col = lerp(lerp(col, _ShadowColor.rgb, _ShadowStrength), col, shadow);

                InputData inputData;
                inputData.positionWS = i.positionWS;
                inputData.normalizedScreenSpaceUV = GetNormalizedScreenSpaceUV(i.positionCS);
                float3 ptLight = 0;
                uint   addCount = GetAdditionalLightsCount();
                LIGHT_LOOP_BEGIN(addCount)
                    Light l = GetAdditionalLight(lightIndex, i.positionWS, half4(1,1,1,1));
                    ptLight += l.color * l.distanceAttenuation * l.shadowAttenuation
                             * saturate(dot(float3(0,1,0), l.direction));
                LIGHT_LOOP_END
                col += ptLight * _PointLightGain * _WarmLightTint.rgb;

                return float4(MixFog(col, i.fogFactor), 1);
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
