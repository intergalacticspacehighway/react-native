# Show React content in the first Android frame

This experimental delegate is for a full-screen ReactActivity that renders
React content immediately. It leaves React Native defaults unchanged.

Copy [FirstDrawActivityDelegate.kt](FirstDrawActivityDelegate.kt) into the
app's Kotlin source set. In MainActivity, import the delegate and use it
instead of DefaultReactActivityDelegate. Keep your existing component name.

```kotlin
import com.facebook.react.examples.firstdraw.FirstDrawActivityDelegate

// Inside MainActivity
override fun createReactActivityDelegate() =
    FirstDrawActivityDelegate(this, mainComponentName)
```

For an app that always opens React, the early-start configuration also calls
`reactHost.start()` immediately after `loadReactNative(this)` in
`MainApplication.onCreate()`. The activity must use that same host.
Early start is separate from the draw policy. It can initialize modules before
an activity exists and consume resources on background-only process starts.

After the delegate loads the app, Android can still measure and lay out the
root and Fabric can mount views. If the root is empty at pre-draw, the
listener cancels drawing for that traversal. It releases on the first child,
on detachment, or on the first pre-draw at least 100 ms after the first check.
A busy main thread can delay that check. The listener never sleeps or waits
for JS on the main thread.

This can keep the system splash visible longer and delay the first displayed
frame. A child may be a placeholder. Apps with native siblings, an existing
splash policy, intentionally empty roots or asynchronous initial content
should evaluate their own readiness condition. The listener affects the
entire window.

Validate cold starts with and without the delegate using the same host
startup policy. Check both time to initial display and time to fully drawn.
Verify the expected content in the first draw independently. Also exercise
an empty root past the deadline, a delayed mount, activity recreation and
leaving the activity before the first mount.
