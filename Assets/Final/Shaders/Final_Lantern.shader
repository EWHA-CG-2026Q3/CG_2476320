// Mid_Lantern 복사, DoF·데칼용 DepthOnly/DepthNormals 패스 추가
// 청사초롱 비단 발광 셰이더
Shader "CG/Final_Lantern"
{
    Properties
    {
        _SilkColor      ("홍사 색", Color)            = (0.722, 0.267, 0.165, 1)
        _BandColor      ("청사 띠 색", Color)          = (0.082, 0.275, 0.522, 1)
        _BandTop        ("띠 위 경계 (v)", Range(0,1)) = 0.88
        _BandBottom     ("띠 아래 경계 (v)", Range(0,1)) = 0.12
        _SilkMap        ("비단 결 텍스처", 2D)         = "white" {}
        _SilkTiling     ("비단 타일링", Float)         = 1.0
        _SilkStrength   ("비단 결 강도", Range(0,1))   = 0.3
        [HDR]
        _GlowCoreColor  ("발광 가운데 색 (HDR)", Color) = (0.996, 0.863, 0.749, 1)
        [HDR]
        _GlowEdgeColor  ("발광 가장자리 색 (HDR)", Color) = (1.0, 0.478, 0.180, 1)
        _GlowIntensity  ("발광 세기", Float)            = 1.4
        _GlowFalloff    ("세로 발광 분포", Float)       = 1.5
        _InnerBoost     ("안쪽면 발광 배율", Float)     = 1.0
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
            #pragma multi_compile_fog

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"

            TEXTURE2D(_SilkMap); SAMPLER(sampler_SilkMap);
            float4 _SilkColor, _BandColor, _GlowCoreColor, _GlowEdgeColor;
            float  _BandTop, _BandBottom;
            float  _SilkTiling, _SilkStrength;
            float  _GlowIntensity, _GlowFalloff, _InnerBoost;

            struct v2f
            {
                float4 positionCS : SV_POSITION;
                float2 uv         : TEXCOORD0;
                float3 normalWS   : TEXCOORD1;
                float3 positionWS : TEXCOORD2;
                float  fogFactor  : TEXCOORD3;
            };

            v2f vert(float3 posOS : POSITION, float3 normalOS : NORMAL, float2 uv : TEXCOORD0)
            {
                v2f o;
                float3 posWS  = TransformObjectToWorld(posOS);
                o.positionCS  = TransformWorldToHClip(posWS);
                o.positionWS  = posWS;
                o.normalWS    = TransformObjectToWorldNormal(normalOS);
                o.uv          = uv;
                o.fogFactor   = ComputeFogFactor(o.positionCS.z);
                return o;
            }

            float4 frag(v2f i) : SV_Target
            {
                bool   isBand   = i.uv.y < _BandBottom || i.uv.y > _BandTop;
                float3 baseCol  = isBand ? _BandColor.rgb : _SilkColor.rgb;
                float  silkTex  = SAMPLE_TEXTURE2D(_SilkMap, sampler_SilkMap, i.uv * _SilkTiling).r;
                baseCol        *= lerp(1.0, silkTex, _SilkStrength);

                float  vertical = pow(sin(PI * i.uv.y), _GlowFalloff);
                vertical        = saturate(vertical);

                float3 N      = normalize(i.normalWS);
                float3 V      = normalize(GetCameraPositionWS() - i.positionWS);
                float  facing = abs(dot(N, V));

                float3 glowColor = lerp(_GlowEdgeColor.rgb, _GlowCoreColor.rgb,
                                        saturate(vertical * facing));
                glowColor = isBand ? glowColor * _BandColor.rgb * 2.0 : glowColor;
                float3 glow = glowColor * _GlowIntensity * _InnerBoost;
                float3 finalCol = baseCol * 0.05 + glow;

                return float4(MixFog(finalCol, i.fogFactor), 1.0);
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
