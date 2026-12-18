# OALocationServices.currentLocation

`currentLocation` returns `nil` before the first fix or when the source or session of the last fix is no longer valid. `lastKnownLocation` can still hold that position.

- System location requires active services and permission. After permission is restored, `currentLocation` stays `nil` until a fix recorded at or after restoration arrives.
- An external GPS fix belongs to the provider session that delivered it. Reconnecting requires a new fix.
- A simulated route position is available only while route animation is running.
- A tunnel position requires an active tunnel simulation and a valid source and session for the original fix.

CarPlay checks `currentLocation` both when displaying **Nearest** and when the driver selects it in Tracks or Favourites.
