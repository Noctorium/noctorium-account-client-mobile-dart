# Noctorium Account for Android

Your Noctorium account on your phone. It does what [account.noctorium.xyz](https://account.noctorium.xyz) does,
in an app:

- **Profile**
  - Your picture: from your photos, Discord's or Telegram's, or none.
  - Your name.
  - Your email.
  - Your password. You can set one for an account made with Discord or Telegram.
- **Two-step verification**: set up an authenticator app from its QR code, get backup codes, turn the
  authenticator off, or turn codes on Telegram on or off.
- **Scrobbling**: see the Last.fm and ListenBrainz accounts every signed-in Noctorium scrobbles to, link
  ListenBrainz with its token, or unlink either.
- **Delete the account**, after typing "delete my account", your password and a two-step code.

Changing your email or password signs out your other devices, as on the website. The app gets the new sign-in back
from the service, so it stays signed in.

Linking Discord or Telegram as ways to sign in, and linking Last.fm, go through those services' own pages. For
those, the app opens account.noctorium.xyz.

It's the phone's half of a pair: the desktop's is
[noctorium-account-client-desktop-rust](https://github.com/Noctorium/noctorium-account-client-desktop-rust).
Written in Dart with Flutter, for Android 8.0 and later.

## Signing in

You can sign in three ways:

- In the browser, with Discord, Telegram or email.
- With your email and password.
- By making a new account.

If two-step verification is on, it asks for the code. The sign-in is kept in Android's keystore.

## Building

```bash
flutter pub get
flutter run                                  # on a phone or an emulator
flutter test --exclude-tags golden           # the tests, as CI runs them
flutter test --update-goldens                # and the screenshot in test/goldens, redrawn
```

## License

GPL-3.0, as the rest of Noctorium.
