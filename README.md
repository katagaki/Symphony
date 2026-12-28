# Forge

Manage App Store releases, Xcode Cloud builds, Google Play tracks and GitHub Actions on iPhone and iPad.

## Configuring sign-in

Set the public client IDs as environment variables in each Xcode Cloud workflow. The post-clone script validates them and writes an ignored configuration file for Debug and Release. Both IDs are required for cloud builds. For local builds, export the same variables and run `./ci_scripts/ci_post_clone.sh` before opening Xcode.

Neither flow needs a client secret. Never embed a secret, service account key or personal token in the app.

### Google Play

1. In [Google Cloud](https://console.cloud.google.com/), enable the Google Play Android Developer API and Google Play Developer Reporting API.
2. Configure the OAuth consent screen with the `https://www.googleapis.com/auth/androidpublisher` and `https://www.googleapis.com/auth/playdeveloperreporting` scopes. Add test users while testing and complete any required verification before public release.
3. Create an [iOS OAuth client](https://developers.google.com/identity/sign-in/ios/start-integrating) for the app bundle ID, normally `com.tsubuzaki.Symphony`.
4. Set `GOOGLE_IOS_CLIENT_ID` to the complete iOS client ID including `.apps.googleusercontent.com`. The build derives the full ID and callback scheme in [OAuth.plist](OAuth.plist).

Each Google account must have Play Console access. You can add several accounts and switch between them in Accounts. The Reporting API lists accessible apps. Publishing actions use the account's existing permissions. Opening an edit can invalidate an earlier edit for the same app and account.

### GitHub Actions

1. Register a [GitHub OAuth app](https://github.com/settings/developers) using the project's homepage and a callback URL you control. Enable [Device Flow](https://docs.github.com/en/apps/oauth-apps/building-oauth-apps/authorizing-oauth-apps#device-flow). This flow uses GitHub's device approval page and does not redirect to the callback URL.
2. Set `GITHUB_CLIENT_ID` to the OAuth app's client ID.

The OAuth app requests the broad `repo` scope to support private repositories. You can add several GitHub accounts and switch between them in Accounts. Removing an account deletes its saved token from this device. GitHub App client IDs and OAuth apps with expiring tokens are also supported: Forge saves the refresh token and renews the access token automatically. Users can revoke the authorization in GitHub settings.

Local builds without the generated configuration default to manual token entry. Google tokens entered manually stay in memory. GitHub credentials are saved in the device Keychain.
