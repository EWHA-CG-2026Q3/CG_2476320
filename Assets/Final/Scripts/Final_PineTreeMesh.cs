// Assets/Final/Scripts/Final_PineTreeMesh.cs
//
// 바탕: S03/S04 커스텀 메시 (vertices·uv·triangles 직접 채우기)
//       S19_DiamondMesh_Faceted 면별 정점 분할 (각 삼각형마다 고유 정점)
// 바꾼 계산:
//   - topRatio: 각 층 위 반지름 = 아래 반지름 × topRatio → 가파른 치마 + 계단형 실루엣
//   - droop: 가장자리 꼭짓점(outer tip)을 아래로 처짐 → 늘어진 가지 느낌
//   - jagged: 가장자리를 하나 걸러 안쪽으로 당겨 톱니 잎 끝 (sides×2 분할)
//     → 각 sector = tip(outer,drooped) + notch(inner,flat) + tip(outer,drooped)
//     → tip→top 삼각형 3개로 분해 (면별 정점 분할 유지)
//   - 맨 위층 topRadius=0 → 뾰족한 나무 꼭대기
//   - 서브메시 2개: 잎(0) + 줄기(1); seed Perlin 흔들림으로 그루마다 다른 형태
//   - UV: 옆면 u=둘레 비율(i/sides), v=높이 비율; 뚜껑 uv=방사형

using System.Collections.Generic;
using UnityEngine;

[ExecuteAlways]
[RequireComponent(typeof(MeshFilter), typeof(MeshRenderer))]
public class Final_PineTreeMesh : MonoBehaviour
{
    [Header("형태")]
    [Range(3, 16)] public int   sides    = 8;
    [Range(1,  8)] public int   tiers    = 4;
    public float height     = 2.5f;
    public float baseRadius = 0.9f;
    [Range(0.3f, 0.9f)]  public float shrink   = 0.65f;
    [Range(0.05f, 0.6f)] public float topRatio = 0.35f;   // 각 층 위 반지름 = 아래 × topRatio
    [Range(0f,  0.5f)]   public float overlap  = 0.25f;
    public int seed = 0;

    [Header("잎 가장자리")]
    [Range(0f,   0.15f)] public float droop  = 0.05f;  // 가장자리 처짐 (m)
    [Range(0.3f, 1f)]    public float jagged = 0.75f;  // 톱니 안쪽 비율 (1=없음)

    [Header("줄기")]
    public float trunkHeight = 0.40f;
    public float trunkRadius = 0.12f;

    void OnValidate() => Build();
    void OnEnable()   => Build();

    void Build()
    {
        int s = Mathf.Max(3, sides);
        int t = Mathf.Max(1, tiers);

        var leafV  = new List<Vector3>(); var leafU  = new List<Vector2>(); var leafT  = new List<int>();
        var trunkV = new List<Vector3>(); var trunkU = new List<Vector2>(); var trunkT = new List<int>();

        float tierH = height / t;
        float yStep = tierH * (1f - overlap);

        for (int i = 0; i < t; i++)
        {
            float yBase = trunkHeight + i * yStep;
            float r0    = baseRadius * Mathf.Pow(shrink, i);
            // 맨 위층은 뾰족하게 (topRadius=0), 나머지는 r0×topRatio
            float r1    = (i == t - 1) ? 0f : r0 * topRatio;

            float rotOffset    = SeedNoise(seed, i, 0) * 25f;
            float radiusJitter = 1f + SeedNoise(seed, i, 1) * 0.08f;
            r0 *= radiusJitter;
            r1 *= radiusJitter;

            AddTierSide(leafV, leafU, leafT, yBase, tierH, r0, r1, s, rotOffset, droop, jagged, i == t - 1);
            AddDiskDroop(leafV, leafU, leafT, yBase, r0, s, rotOffset, droop);
        }

        // 줄기: 일반 Frustum + 위아래 뚜껑
        AddFrustum(trunkV, trunkU, trunkT, 0f, trunkHeight, trunkRadius * 1.1f, trunkRadius, s, 0f);
        AddDisk(trunkV, trunkU, trunkT, 0f,         trunkRadius * 1.1f, s, false, 0f);
        AddDisk(trunkV, trunkU, trunkT, trunkHeight, trunkRadius,        s, true,  0f);

        var allV = new List<Vector3>(leafV); allV.AddRange(trunkV);
        var allU = new List<Vector2>(leafU); allU.AddRange(trunkU);
        int offset = leafV.Count;
        var trunkTOff = new List<int>(trunkT.Count);
        foreach (int idx in trunkT) trunkTOff.Add(idx + offset);

        var mesh = new Mesh();
        mesh.name = "Final_PineTree";
        mesh.subMeshCount = 2;
        mesh.SetVertices(allV);
        mesh.SetUVs(0, allU);
        mesh.SetTriangles(leafT,     0);
        mesh.SetTriangles(trunkTOff, 1);
        mesh.RecalculateNormals();
        mesh.RecalculateTangents();
        mesh.RecalculateBounds();
        GetComponent<MeshFilter>().sharedMesh = mesh;
    }

    float SeedNoise(int sd, int tier, int ch)
    {
        return Mathf.PerlinNoise(sd * 0.13f + tier * 1.37f + ch * 7.3f,
                                  sd * 0.27f + tier * 2.17f) * 2f - 1f;
    }

    // 층 옆면: 각 sector = 톱니 3삼각형 (면별 정점 분할)
    // sector i 의 바닥: outL(outer tip, drooped) → innM(inner notch, flat) → outR(outer tip, drooped)
    // 위쪽: topL, topR (tipTop=true 이면 (0,y+h,0) 뾰족)
    void AddTierSide(List<Vector3> V, List<Vector2> U, List<int> T,
                     float y, float h, float r0, float r1, int s,
                     float rotDeg, float droop, float jagged, bool tipTop)
    {
        float da  = 2f * Mathf.PI / s;
        float rot = rotDeg * Mathf.Deg2Rad;
        for (int i = 0; i < s; i++)
        {
            float a0  = i        * da + rot;
            float aMid = (i + 0.5f) * da + rot;
            float a1  = (i + 1) * da + rot;

            var outL = new Vector3(r0 * Mathf.Cos(a0),         y - droop, r0 * Mathf.Sin(a0));
            var innM = new Vector3(r0 * jagged * Mathf.Cos(aMid), y,      r0 * jagged * Mathf.Sin(aMid));
            var outR = new Vector3(r0 * Mathf.Cos(a1),         y - droop, r0 * Mathf.Sin(a1));
            var topL = tipTop ? new Vector3(0f, y + h, 0f) : new Vector3(r1 * Mathf.Cos(a0), y + h, r1 * Mathf.Sin(a0));
            var topR = tipTop ? new Vector3(0f, y + h, 0f) : new Vector3(r1 * Mathf.Cos(a1), y + h, r1 * Mathf.Sin(a1));

            float u0 = (float)i / s, uM = (i + 0.5f) / s, u1 = (float)(i + 1) / s;
            int vi;

            // Triangle 1: outL → topL → innM (왼쪽)
            vi = V.Count;
            V.Add(outL); U.Add(new Vector2(u0, 0f));
            V.Add(topL); U.Add(new Vector2(u0, 1f));
            V.Add(innM); U.Add(new Vector2(uM, 0f));
            T.Add(vi); T.Add(vi + 1); T.Add(vi + 2);

            // Triangle 2: innM → topL → topR (상단)
            vi = V.Count;
            V.Add(innM); U.Add(new Vector2(uM, 0f));
            V.Add(topL); U.Add(new Vector2(u0, 1f));
            V.Add(topR); U.Add(new Vector2(u1, 1f));
            T.Add(vi); T.Add(vi + 1); T.Add(vi + 2);

            // Triangle 3: innM → topR → outR (오른쪽)
            vi = V.Count;
            V.Add(innM); U.Add(new Vector2(uM, 0f));
            V.Add(topR); U.Add(new Vector2(u1, 1f));
            V.Add(outR); U.Add(new Vector2(u1, 0f));
            T.Add(vi); T.Add(vi + 1); T.Add(vi + 2);
        }
    }

    // 처짐 있는 아랫면 디스크 (center at y, outer edge at y-droop, 아래 방향)
    void AddDiskDroop(List<Vector3> V, List<Vector2> U, List<int> T,
                      float y, float r, int s, float rotDeg, float droop)
    {
        float da  = 2f * Mathf.PI / s;
        float rot = rotDeg * Mathf.Deg2Rad;
        int center = V.Count;
        V.Add(new Vector3(0f, y, 0f)); U.Add(new Vector2(0.5f, 0.5f));
        for (int i = 0; i <= s; i++)
        {
            float a  = i * da + rot;
            float cx = r * Mathf.Cos(a), cz = r * Mathf.Sin(a);
            V.Add(new Vector3(cx, y - droop, cz));
            U.Add(new Vector2(cx / r * 0.5f + 0.5f, cz / r * 0.5f + 0.5f));
        }
        for (int i = 0; i < s; i++)
        {
            int a = center + 1 + i, b = center + 2 + i;
            T.Add(center); T.Add(a); T.Add(b); // 아래 방향
        }
    }

    // 줄기용 일반 Frustum (면별 분할)
    void AddFrustum(List<Vector3> V, List<Vector2> U, List<int> T,
                    float y, float h, float r0, float r1, int s, float rotDeg)
    {
        float da  = 2f * Mathf.PI / s;
        float rot = rotDeg * Mathf.Deg2Rad;
        for (int i = 0; i < s; i++)
        {
            float a0 = i * da + rot, a1 = (i + 1) * da + rot;
            var bl = new Vector3(r0 * Mathf.Cos(a0), y,     r0 * Mathf.Sin(a0));
            var br = new Vector3(r0 * Mathf.Cos(a1), y,     r0 * Mathf.Sin(a1));
            var tr = new Vector3(r1 * Mathf.Cos(a1), y + h, r1 * Mathf.Sin(a1));
            var tl = new Vector3(r1 * Mathf.Cos(a0), y + h, r1 * Mathf.Sin(a0));
            float u0 = (float)i / s, u1 = (float)(i + 1) / s;
            int vi = V.Count;
            V.Add(bl); U.Add(new Vector2(u0, 0f));
            V.Add(br); U.Add(new Vector2(u1, 0f));
            V.Add(tr); U.Add(new Vector2(u1, 1f));
            V.Add(tl); U.Add(new Vector2(u0, 1f));
            T.Add(vi); T.Add(vi + 2); T.Add(vi + 1);
            T.Add(vi); T.Add(vi + 3); T.Add(vi + 2);
        }
    }

    void AddDisk(List<Vector3> V, List<Vector2> U, List<int> T,
                 float y, float r, int s, bool up, float rotDeg)
    {
        float da  = 2f * Mathf.PI / s;
        float rot = rotDeg * Mathf.Deg2Rad;
        int center = V.Count;
        V.Add(new Vector3(0f, y, 0f)); U.Add(new Vector2(0.5f, 0.5f));
        for (int i = 0; i <= s; i++)
        {
            float a  = i * da + rot;
            float cx = r * Mathf.Cos(a), cz = r * Mathf.Sin(a);
            V.Add(new Vector3(cx, y, cz));
            U.Add(new Vector2(cx / r * 0.5f + 0.5f, cz / r * 0.5f + 0.5f));
        }
        for (int i = 0; i < s; i++)
        {
            int a = center + 1 + i, b = center + 2 + i;
            if (up) { T.Add(center); T.Add(b); T.Add(a); }
            else    { T.Add(center); T.Add(a); T.Add(b); }
        }
    }
}
