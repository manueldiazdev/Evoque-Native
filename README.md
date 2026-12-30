# Evoque for iOS

Evoque is a SwiftUI skincare diary for iOS 16.6 and later. It uses Apple frameworks for sign-in, camera capture, face detection, storage, and networking. Routine analysis runs on the existing Evoque Express server.

## Run the app

1. Open `Evoque.xcodeproj` in Xcode 16 or later. Select the **Evoque** scheme and an iPhone simulator or device, then press **⌘R**.
2. Sign in with Apple or Google. Debug builds also have **Test Login**. Use a physical iPhone to test the front camera.
3. From **Photo diary**, choose **Take photo**. You can use the shutter or let the camera count down while one face stays close enough for ten seconds.
4. Open **AM / PM routine**, enter the Express server URL and its diary pairing token, and tap **Connect**. Debug builds accept local HTTP such as `http://127.0.0.1:4000` on the simulator. On a phone, use the server’s LAN address. Release builds require HTTPS.
5. Choose AM or PM, take a new photo or select up to three diary photos, then enter products in usage order or select **No products used**. Ingredient labels and notes are optional. **Submit for analysis** opens the new entry under **Recent routines**. The app refreshes that entry while the worker processes it.

The server’s `npm run --silent pair` command issues a diary token. The OpenAI API key belongs in the server environment. **⌘U** runs the XCTest suite.

## Read the code

Start in `Evoque/App/EvoqueApp.swift`. It owns the session and chooses the login or signed-in screen. `SignedInView.swift` creates one diary view model for the signed-in account and passes it to the camera and routine flows.

| Feature in `Evoque/Features` | Start here | What to follow |
| --- | --- | --- |
| Account | `SessionViewModel.swift` | Sign-in, provider verification, session restore, and sign-out |
| Diary | `DiaryViewModel.swift` | Loading and saving photos through `DiaryStore`, plus the grid and full-size photo views |
| Camera | `CameraViewModel.swift` | Permission, capture state, and the save callback. `CameraSession` owns AVFoundation and Vision. |
| Routines | `RoutineViewModel.swift` | Pairing, the editable draft, submission, polling, and displaying the result |

To trace a routine upload, follow the submit button in `RoutineView` to `RoutineViewModel.submit`. The view model asks `RoutineService` to prepare the submission. `RoutineOutbox` saves the request ID, timestamp, and multipart body before `RoutineAPI` sends it. An unconfirmed submission remains available after relaunch. Tapping **Retry submission** sends the saved request again so Express can return the original entry.

## Upgrading an existing installation

The app uses the original bundle ID and signing team. Install it over the existing app to retain its container. On first access it reads the previous MMKV records and imports diary ownership, photo references, pairings, and pending submissions. Google users sign in once with the same Google account to reconnect their diary. New diary tokens and Google refresh tokens are stored in the device Keychain.
