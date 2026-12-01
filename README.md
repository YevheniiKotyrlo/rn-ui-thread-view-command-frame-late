# Android: a view command dispatched on the UI thread runs a frame late

On Android, a `scrollTo` view command dispatched on the UI thread from a frame callback does not run in that frame: the
ScrollView draws that frame at its old offset and reaches the new one a frame later, while a view moved in the same
callback is already at its new place.

`ReproducerApp/App.tsx` renders a `ScrollView` (`nativeID="scroller"`) and a red bar beside it (`nativeID="marker"`).
`ReproducerApp/android/app/src/main/java/com/reproducerapp/MainActivity.kt` finds both with `ReactFindViewUtil` and,
from a frame callback posted to `ReactChoreographer`'s `NATIVE_ANIMATED_MODULE` queue, scrolls the ScrollView by 8 dp
more each frame for 20 frames and moves the bar up by the same offset in the same callback:

1. "direct": the callback calls `View.scrollTo` on the ScrollView;
2. "command": the callback calls `FabricUIManager.dispatchCommand(surfaceId, reactTag, "scrollTo", [0, y, false])`.

For each frame it logs the scrollY it asked for and the ScrollView's `scrollY` in that frame's `OnPreDrawListener`.

```sh
./reproduce.sh
```

`reproduce.sh` builds the release APK for the attached device's ABI, installs and starts it, waits for the two phases
to finish and reads the log. It needs adb with one Android device attached (`ANDROID_SERIAL` picks one of several),
node, yarn and a JDK.

Expected: in both phases each frame draws at the scrollY it asked for. Seen: in the "command" phase each frame draws at
the scrollY the frame before asked for.

Exit 1 while a frame of the "command" phase draws at the scrollY the frame before asked for, 0 once every frame of it
draws at the scrollY it asked for, 2 when another step fails, among them a frame of the "direct" phase drawing at
another scrollY than it asked for.
