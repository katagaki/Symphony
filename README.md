# Conductor

Manage App Store releases, Xcode Cloud builds, Google Play tracks and GitHub Actions on iPhone and iPad.

## Configuring sign-in

Set the following user-defined build settings on the Symphony target for both Debug and Release. These are public identifiers. Never embed a client secret, service account key or personal token in the app.

### Google Play

1. In [Google Cloud](https://console.cloud.google.com/), enable the Google Play Android Developer API and Google Play Developer Reporting API.
2. Configure the OAuth consent screen with the `https://www.googleapis.com/auth/androidpublisher` and `https://www.googleapis.com/auth/playdeveloperreporting` scopes. Add test users while testing and complete any required verification before public release.
3. Create an [iOS OAuth client](https://developers.google.com/identity/sign-in/ios/start-integrating) for the app bundle ID, normally `com.tsubuzaki.Symphony`.
4. Set `GOOGLE_IOS_CLIENT_PREFIX` to the part of the client ID before `.apps.googleusercontent.com`. The build derives the full ID and callback scheme in [OAuth.plist](OAuth.plist).

The Google account must have Play Console access. The Reporting API lists accessible apps. Publishing actions use the account's existing permissions. Opening an edit can invalidate an earlier edit for the same app and account.

### GitHub Actions

1. Register a [GitHub OAuth app](https://github.com/settings/developers) using the project's homepage and a callback URL you control. Enable [Device Flow](https://docs.github.com/en/apps/oauth-apps/building-oauth-apps/authorizing-oauth-apps#device-flow). This flow uses GitHub's device approval page and does not redirect to the callback URL.
2. Set `GITHUB_CLIENT_ID` to the OAuth app's client ID.

The OAuth app requests the broad `repo` scope to support private repositories. Disconnect removes the saved token from this device. Users can revoke the authorization in GitHub settings.

Each provider defaults to manual token entry when its build setting is `unconfigured`. Google tokens entered manually stay in memory. GitHub credentials are saved in the device Keychain.
