// Assets/Final/Scripts/Final_PuddleMesh.cs
// 얼음 웅덩이 코드 메시. 중심에서 방사형으로 정점을 배치한 뒤
// 각 방향마다 반지름을 value noise로 흔들어 불규칙한 웅덩이 윤곽을 만든다.
// UV: 로컬 XZ 평면을 [-1,1] → [0,1] 로 매핑, 접선도 함께 계산.

using UnityEngine;
#if UNITY_EDITOR
using UnityEditor;
#endif

[ExecuteAlways]
[RequireComponent(typeof(MeshFilter), typeof(MeshRenderer))]
public class Final_PuddleMesh : MonoBehaviour
{
    [Header("Shape")]
    [Range(8, 64)]  public int   segments   = 24;   // 둘레 분할 수
    [Range(1, 8)]   public int   rings      = 3;    // 중심~가장자리 링 수 (내부 삼각망)
                    public float radius     = 1.2f; // 평균 반지름 (m)
    [Range(0, 0.5f)]public float jitter     = 0.25f;// 반지름 흔들림 비율
                    public int   seed       = 42;

    [Header("Surface")]
    [Range(0, 0.04f)] public float thickness = 0.01f; // 살짝 위로 올림
    [Range(0, 0.08f)] public float rimHeight = 0.03f; // 가장자리 살짝 올린 높이 (얼음 테두리)

    [Header("Material")]
    public Material iceMaterial;

    MeshFilter   _mf;
    MeshRenderer _mr;

    void OnEnable()   { Rebuild(); }
    void OnValidate() { Rebuild(); }

    public void Rebuild()
    {
        if (_mf == null) _mf = GetComponent<MeshFilter>();
        if (_mr == null) _mr = GetComponent<MeshRenderer>();

        _mf.sharedMesh     = Build();
        if (iceMaterial != null)
            _mr.sharedMaterial = iceMaterial;
    }

    Mesh Build()
    {
        var rng = new System.Random(seed);
        int S   = Mathf.Max(segments, 3);
        int R   = Mathf.Max(rings, 1);

        // ── 가장자리 반지름 흔들기 (각도마다 한 번만 결정) ────────────────
        float[] edgeR = new float[S];
        for (int s = 0; s < S; s++)
        {
            float noise = (float)(rng.NextDouble() * 2.0 - 1.0);  // -1~1
            edgeR[s] = radius * (1f + noise * jitter);
        }

        // ── 정점 배치 ────────────────────────────────────────────────────
        // 중심 1개 + (R-1)개 내부 링 + 1개 가장자리 링
        int vtxCount = 1 + R * S;
        var verts   = new Vector3[vtxCount];
        var uvs     = new Vector2[vtxCount];
        var tangents = new Vector4[vtxCount];

        // 중심
        verts[0]    = new Vector3(0, thickness, 0);
        uvs[0]      = new Vector2(0.5f, 0.5f);
        tangents[0] = new Vector4(1, 0, 0, 1);

        for (int r = 0; r < R; r++)
        {
            float t = (r + 1f) / R;   // 0 < t <= 1 (가장자리가 1)
            for (int s = 0; s < S; s++)
            {
                float ang = 2f * Mathf.PI * s / S;
                float rr  = Mathf.Lerp(0f, edgeR[s], t);
                float y   = thickness + (r == R - 1 ? rimHeight : 0f); // 가장자리만 rimHeight
                float x   = rr * Mathf.Cos(ang);
                float z   = rr * Mathf.Sin(ang);

                int vi      = 1 + r * S + s;
                verts[vi]   = new Vector3(x, y, z);
                uvs[vi]     = new Vector2(x / (radius * 1.5f) * 0.5f + 0.5f,
                                           z / (radius * 1.5f) * 0.5f + 0.5f);
                // 접선: 둘레 접선 방향
                float tx =  -Mathf.Sin(ang);
                float tz =   Mathf.Cos(ang);
                tangents[vi] = new Vector4(tx, 0, tz, 1);
            }
        }

        // ── 삼각형 인덱스 ─────────────────────────────────────────────────
        // 중심 → 첫 번째 링: S개 삼각형
        // 링 사이: S개 사각형 → S*2개 삼각형
        int triCount = S + (R - 1) * S * 2;
        var tris = new int[triCount * 3];
        int ti   = 0;

        // 중심 팬
        for (int s = 0; s < S; s++)
        {
            int a = 1 + s;
            int b = 1 + (s + 1) % S;
            tris[ti++] = 0; tris[ti++] = a; tris[ti++] = b;
        }

        // 링 사이 스트립
        for (int r = 0; r < R - 1; r++)
        {
            int innerBase = 1 + r * S;
            int outerBase = 1 + (r + 1) * S;
            for (int s = 0; s < S; s++)
            {
                int s1  = (s + 1) % S;
                int ia  = innerBase + s;
                int ib  = innerBase + s1;
                int oa  = outerBase + s;
                int ob  = outerBase + s1;
                tris[ti++] = ia; tris[ti++] = oa; tris[ti++] = ib;
                tris[ti++] = ib; tris[ti++] = oa; tris[ti++] = ob;
            }
        }

        var mesh = new Mesh { name = "Final_PuddleMesh" };
        mesh.vertices  = verts;
        mesh.uv        = uvs;
        mesh.tangents  = tangents;
        mesh.triangles = tris;
        mesh.RecalculateNormals();
        mesh.RecalculateBounds();
        return mesh;
    }

#if UNITY_EDITOR
    [MenuItem("Tools/Final/Create Ice Puddle")]
    static void CreatePuddle()
    {
        var go  = new GameObject("Final_IcePuddle");
        Undo.RegisterCreatedObjectUndo(go, "Create Ice Puddle");
        go.AddComponent<MeshFilter>();
        go.AddComponent<MeshRenderer>();
        var pm  = go.AddComponent<Final_PuddleMesh>();

        string matPath = "Assets/Final/Materials/Final_Mat_IceFresnel.mat";
        var mat = AssetDatabase.LoadAssetAtPath<Material>(matPath);
        if (mat == null)
        {
            var shader = Shader.Find("Final/IceFresnel");
            if (shader != null)
            {
                mat = new Material(shader) { name = "Final_Mat_IceFresnel" };
                if (!AssetDatabase.IsValidFolder("Assets/Final/Materials"))
                    AssetDatabase.CreateFolder("Assets/Final", "Materials");
                AssetDatabase.CreateAsset(mat, matPath);
                AssetDatabase.SaveAssets();
            }
        }
        pm.iceMaterial = mat;
        pm.Rebuild();

        Selection.activeGameObject = go;
        Debug.Log("[Final] Ice Puddle created. 씬에서 위치를 조정하고 Reflection Probe를 추가하세요.");
    }
#endif
}
