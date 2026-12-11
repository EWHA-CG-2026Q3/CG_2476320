using UnityEditor;
using UnityEngine;

// Final_SnowBezierPatch 제어점을 Scene 뷰에서 직접 끌어서 편집하는 에디터.
// 사용법: 언덕 선택 → 노란 점 클릭 → 나타나는 이동 핸들로 드래그 (Ctrl+Z 되돌리기 가능)
[CustomEditor(typeof(Final_SnowBezierPatch))]
public class Final_SnowBezierPatchEditor : Editor
{
    int _selected = -1;

    public override void OnInspectorGUI()
    {
        DrawDefaultInspector();
        var patch = (Final_SnowBezierPatch)target;
        EditorGUILayout.Space();
        EditorGUILayout.HelpBox("Scene 뷰에서 노란 점을 클릭하면 이동 핸들이 나타나요. 끌어서 곡면 모양을 바꿀 수 있어요.", MessageType.Info);
        if (_selected >= 0)
            EditorGUILayout.LabelField("선택한 제어점", $"#{_selected}  (u {_selected / 4}, v {_selected % 4})");
        if (GUILayout.Button("기본 제어점으로 되돌리기"))
        {
            Undo.RecordObject(patch, "Reset Control Points");
            patch.SetDefaultControlPoints();
            patch.Rebuild();
            _selected = -1;
        }
    }

    void OnSceneGUI()
    {
        var patch = (Final_SnowBezierPatch)target;
        if (patch.controlPoints == null || patch.controlPoints.Length != 16) return;

        var shown = patch.BumpedPoints();          // 화면에 보이는 위치 (seed/bumpiness 적용)
        var tr = patch.transform;

        for (int i = 0; i < 16; i++)
        {
            Vector3 world = tr.TransformPoint(shown[i]);
            float size = HandleUtility.GetHandleSize(world) * 0.08f;
            Handles.color = i == _selected ? Color.red : Color.yellow;
            if (Handles.Button(world, Quaternion.identity, size, size * 1.2f, Handles.SphereHandleCap))
            {
                _selected = i;
                Repaint();
            }
        }

        if (_selected < 0) return;

        Vector3 selWorld = tr.TransformPoint(shown[_selected]);
        EditorGUI.BeginChangeCheck();
        Vector3 moved = Handles.PositionHandle(selWorld, tr.rotation);
        if (EditorGUI.EndChangeCheck())
        {
            Undo.RecordObject(patch, "Move Bezier Control Point");
            Vector3 deltaLocal = tr.InverseTransformPoint(moved) - shown[_selected];
            patch.controlPoints[_selected] += deltaLocal;   // 저장된 제어점에 이동량만 더하기
            patch.Rebuild();
            EditorUtility.SetDirty(patch);
        }
    }
}
