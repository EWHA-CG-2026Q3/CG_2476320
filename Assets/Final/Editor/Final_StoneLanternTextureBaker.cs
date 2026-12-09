// Assets/Final/Editor/Final_StoneLanternTextureBaker.cs
// 직접 만든 텍스처 — Perlin 노이즈 fBm으로 돌 Base / Normal / Occlusion 생성
// (외부 CC0 텍스처로 교체 가능; 출처는 PLAN_Final.md에 기록할 것)
// 메뉴: Tools/Final/Bake Stone Lantern Textures

using System.IO;
using UnityEditor;
using UnityEngine;

public static class Final_StoneLanternTextureBaker
{
    const int SIZE = 512;

    [MenuItem("Tools/Final/Bake Stone Lantern Textures")]
    public static void Bake()
    {
        string folder = Path.Combine(Application.dataPath, "Final/Textures");
        Directory.CreateDirectory(folder);

        // 높이맵 먼저 계산 (법선맵 Sobel 필터용)
        float[] h = new float[SIZE * SIZE];
        for (int y = 0; y < SIZE; y++)
        for (int x = 0; x < SIZE; x++)
            h[y * SIZE + x] = FBm((float)x / SIZE, (float)y / SIZE, 6, 2f, 0.5f);

        var baseP = new Color[SIZE * SIZE];
        var normP = new Color[SIZE * SIZE];
        var aoP   = new Color[SIZE * SIZE];

        for (int y = 0; y < SIZE; y++)
        for (int x = 0; x < SIZE; x++)
        {
            int idx = y * SIZE + x;
            float hi = h[idx];

            // Base: 돌 회색 + 거친 얼룩
            float gray   = Mathf.Lerp(0.33f, 0.60f, hi);
            float coarse = FBm((float)x / SIZE * 1.5f, (float)y / SIZE * 1.5f, 2, 2f, 0.5f);
            gray = Mathf.Lerp(gray, gray * 0.72f, coarse * 0.35f);
            baseP[idx] = new Color(gray, gray * 0.97f, gray * 0.93f, 1f);

            // Normal: Sobel로 높이 기울기 → 법선
            int xp = Mathf.Min(x + 1, SIZE - 1), xm = Mathf.Max(x - 1, 0);
            int yp = Mathf.Min(y + 1, SIZE - 1), ym = Mathf.Max(y - 1, 0);
            float dX = (h[y * SIZE + xp] - h[y * SIZE + xm]) * 2f;
            float dY = (h[yp * SIZE + x] - h[ym * SIZE + x]) * 2f;
            Vector3 n = new Vector3(-dX, -dY, 1f).normalized;
            normP[idx] = new Color(n.x * 0.5f + 0.5f, n.y * 0.5f + 0.5f, n.z * 0.5f + 0.5f, 1f);

            // Occlusion: 저주파 음영
            float ao = Mathf.Pow(FBm((float)x / SIZE * 3f, (float)y / SIZE * 3f, 3, 2f, 0.5f), 1.4f);
            aoP[idx] = new Color(ao, ao, ao, 1f);
        }

        WritePng(baseP, Path.Combine(folder, "Final_T_Stone_Base.png"), sRGB: true);
        WritePng(normP, Path.Combine(folder, "Final_T_Stone_Normal.png"), sRGB: false);
        WritePng(aoP,   Path.Combine(folder, "Final_T_Stone_Occlusion.png"), sRGB: false);

        AssetDatabase.Refresh();

        // Normal map import 설정
        string normAsset = "Assets/Final/Textures/Final_T_Stone_Normal.png";
        AssetDatabase.ImportAsset(normAsset);
        var imp = AssetImporter.GetAtPath(normAsset) as TextureImporter;
        if (imp != null) { imp.textureType = TextureImporterType.NormalMap; imp.SaveAndReimport(); }

        Debug.Log("[Final] Stone textures baked → Assets/Final/Textures/");
    }

    static float FBm(float x, float y, int oct, float lac, float gain)
    {
        float v = 0f, amp = 0.5f, freq = 1f;
        for (int i = 0; i < oct; i++)
        {
            v    += Mathf.PerlinNoise(x * freq + 13.7f, y * freq + 7.3f) * amp;
            freq *= lac;
            amp  *= gain;
        }
        return Mathf.Clamp01(v);
    }

    static void WritePng(Color[] pixels, string fullPath, bool sRGB)
    {
        var tex = new Texture2D(SIZE, SIZE, TextureFormat.RGB24, false, !sRGB);
        tex.SetPixels(pixels);
        tex.Apply();
        File.WriteAllBytes(fullPath, tex.EncodeToPNG());
        Object.DestroyImmediate(tex);
    }
}
