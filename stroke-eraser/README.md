# stroke-eraser

A third eraser type in the notes toolbar: **Stroke eraser**. Every stroke it touches
is deleted completely, instead of erasing only the part under the eraser. One swipe is one
undo step. Requires xovi with qt-resource-rebuilder.

Pick it in the Eraser menu next to the normal and the selection eraser. The eraser size
sets how close the eraser has to come to a stroke. With
[`eraser-end-uses-eraser-tool`](../eraser-end-uses-eraser-tool/) the Marker's eraser end
uses the stroke eraser too.

## How it works

xochitl has no stroke eraser, and its QML never gets the points of a stroke. So
there are two parts:

- **`stroke-eraser-pen`** (systemd service, Go, standard library only) reads the Marker's
  input device (`/dev/input/event*`, without grabbing it, so xochitl is unaffected) and
  writes the path of each stroke to `/tmp/stroke-eraser/last.json`.
- **`stroke-eraser.qmd`** (xochitl patch) adds the menu entry. When a stroke-eraser stroke
  ends, it reads that path and maps it onto the page (raw digitizer → screen →
  `tileManager.viewToScene`). Landscape is handled by checking the four screen rotations
  against the eraser stroke xochitl drew. Then xochitl does the rest: for points along the
  path, `SceneController.getLineBoundingRectsToBeSelected` (an exact hit test on the
  strokes' ink) finds the touched strokes, `addSelectionRect` selects exactly those, and
  `deleteSelectedItems` deletes them, as if you had selected them and pressed delete.

The stroke eraser is xochitl's normal Eraser tool plus a flag on the toolbar
(`strokeEraserMode`, saved in `/home/root/.local/share/stroke-eraser/mode`), so drawing
the eraser line, the size options and the eraser end work as usual.

## Install

```sh
./deploy.sh stroke-eraser            # builds stroke-eraser-pen (Docker), restarts the UI
./deploy.sh stroke-eraser --uninstall
```

## Notes

- Written against reMarkable OS 3.29 (Paper Pro Move). The patch includes a copy of
  xochitl's stroke handler (`DeviceSceneView.qml`) and eraser menu (`EraserMenu.qml`); if
  they change in another OS version, re-check the patch.
- After an OS update, re-run `./deploy.sh stroke-eraser` (the service lives on the system
  partition).
- If the service isn't running, the stroke eraser does nothing. Log:
  `journalctl -u xochitl | grep stroke-eraser` (one line per swipe: hit tests, deleted
  strokes, time) and `journalctl -u stroke-eraser-pen`.
