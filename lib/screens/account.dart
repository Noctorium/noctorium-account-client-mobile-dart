/// The account page: what account.noctorium.xyz's dashboard does, on a phone. The picture, the name, the email
/// and the password; two-step verification; the Last.fm and ListenBrainz linked for scrobbling; and deleting.
library;

import '../app_icon.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../app.dart';
import '../service.dart';
import '../theme.dart';
import '../update.dart';
import '../widgets/mark.dart';
import 'people.dart';

/// What deleting asks to be typed, as the service checks it.
const deletePhrase = 'delete my account';

/// The account as `/api/auth/me` describes it, beyond the name and picture.
class Profile {
  const Profile({
    this.hasPassword = false,
    this.totp = false,
    this.telegramCodes = false,
    this.discord = false,
    this.telegram = false,
    this.username,
    this.private = false,
    this.people = const {},
  });

  factory Profile.fromMe(Map<String, dynamic> user) {
    bool flag(String a, String b) => (user[a] is Map && user[a][b] == true);
    return Profile(
      hasPassword: user['hasPassword'] == true,
      totp: flag('twoStep', 'totp'),
      telegramCodes: flag('twoStep', 'telegram'),
      discord: flag('linked', 'discord'),
      telegram: flag('linked', 'telegram'),
      username: user['username'] as String?,
      private: user['private'] == true,
      people: {
        if (user['people'] case final Map<String, dynamic> people)
          for (final MapEntry(:key, :value) in people.entries)
            if (value is int) key: value,
      },
    );
  }

  final bool hasPassword;
  final bool totp;
  final bool telegramCodes;
  final bool discord;
  final bool telegram;

  /// What people find the account by; none from a service from before usernames.
  final String? username;

  /// Private: the rest of the profile is for friends.
  final bool private;

  /// How many friends, followers and following there are.
  final Map<String, int> people;

  /// Whether a change of email, password or deleting needs a two-step code as well as the password.
  bool get asksForCode => totp || telegramCodes;
}

/// Picks a picture for the profile: the phone's own photo picker, shrunk so it fits under the service's 512 KB.
typedef PicturePicker = Future<List<int>?> Function();

Future<List<int>?> pickFromPhotos() async {
  final picked = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 512, maxHeight: 512, imageQuality: 85);
  return picked?.readAsBytes();
}

class AccountScreen extends StatefulWidget {
  const AccountScreen({
    super.key,
    required this.deps,
    required this.token,
    required this.account,
    required this.update,
    required this.onSignedOut,
    required this.onToken,
    this.pickPicture = pickFromPhotos,
  });

  final Dependencies deps;
  final String token;
  final Account? account;
  final Future<Release?> update;
  final Future<void> Function({String? notice}) onSignedOut;
  final Future<void> Function(String token) onToken;
  final PicturePicker pickPicture;

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  late String _token = widget.token;
  Account? _account;
  Profile? _profile;
  Map<String, dynamic> _scrobblers = {};
  bool _busy = false;

  /// The authenticator being set up: its secret and QR code.
  String? _totpSecret;
  List<int>? _totpQr;

  /// Backup codes, once, just after they are made.
  List<String>? _backupCodes;

  final _name = TextEditingController();
  final _username = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  final _current = TextEditingController();
  final _code = TextEditingController();
  final _listenBrainz = TextEditingController();
  final _delete = TextEditingController();

  NoctoriumService get _service => widget.deps.service;

  @override
  void initState() {
    super.initState();
    _account = widget.account;
    _name.text = widget.account?.displayName ?? '';
    _read();
  }

  @override
  void dispose() {
    for (final c in [_name, _username, _email, _password, _confirm, _current, _code, _listenBrainz, _delete]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Reads the account afresh: who it is, and what is linked.
  Future<void> _read() async {
    try {
      final me = await _service.call(_token, 'GET', '/api/auth/me');
      final scrobblers = await _service.call(_token, 'GET', '/api/scrobblers');
      if (!mounted) return;
      final user = me['user'];
      setState(() {
        _account = Account.fromJson(user) ?? _account;
        if (user is Map<String, dynamic>) {
          final was = _profile?.username ?? '';
          _profile = Profile.fromMe(user);
          // Kept while something else is typed over it.
          if (_username.text == was) _username.text = _profile?.username ?? '';
        }
        if (_name.text.isEmpty) _name.text = _account?.displayName ?? '';
        _scrobblers = scrobblers;
      });
    } on ServiceException catch (problem) {
      if (problem.failure == Failure.signedOut) return widget.onSignedOut(notice: problem.message);
      if (mounted) _say(problem.message, true);
    }
  }

  /// One change: sent, and once made the account is read again. [then] gets the answer first.
  Future<void> _change(String method, String path, {Map<String, Object?>? body, List<int>? jpeg, void Function(Map<String, dynamic>)? then}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final answer = await _service.call(_token, method, path, body: body, jpeg: jpeg);
      // An email or password change hands back a new token: the old one was signed out with every other device.
      if (answer['token'] case final String token when token.isNotEmpty) {
        _token = token;
        await widget.onToken(token);
      }
      if (body?['action'] == 'delete') {
        await widget.onSignedOut(notice: 'Your account was deleted.');
        return;
      }
      then?.call(answer);
      for (final c in [_email, _password, _confirm, _current, _code, _listenBrainz]) {
        c.clear();
      }
      if (mounted) _say('Done.', false);
      await _read();
    } on ServiceException catch (problem) {
      if (problem.failure == Failure.signedOut) return widget.onSignedOut(notice: problem.message);
      if (mounted) _say(problem.message, true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _profileAction(String action, [Map<String, Object?> fields = const {}]) =>
      _change('POST', '/api/account/profile', body: {'action': action, ...fields});

  Future<void> _security(String action, [Map<String, Object?> fields = const {}, void Function(Map<String, dynamic>)? then]) =>
      _change('POST', '/api/account/security', body: {'action': action, ...fields}, then: then);

  /// What the last change came to, in words, and whether it went wrong: at the foot of the screen, where it is
  /// seen whichever card the button was on.
  void _say(String words, bool wrong) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(words, style: TextStyle(color: wrong ? Night.error : Night.text)),
        backgroundColor: Night.raised,
        behavior: SnackBarBehavior.floating,
      ));
  }

  String? get _codeOrNull => _code.text.trim().isEmpty ? null : _code.text.trim();

  @override
  Widget build(BuildContext context) {
    final profile = _profile;
    final padding = MediaQuery.paddingOf(context);
    return Scaffold(
      body: RefreshIndicator(
        onRefresh: _read,
        child: ListView(
          padding: EdgeInsets.fromLTRB(16, padding.top + 16, 16, padding.bottom + 24),
          children: [
            _header(),
            const SizedBox(height: 12),
            if (profile == null)
              const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
            else ...[
              _card('Profile', _profileCard(profile)),
              if (profile.username != null) _card('People', _peopleCard(profile)),
              _card('Two-step verification', _twoStepCard(profile), detail: profile.asksForCode ? 'On' : 'Off'),
              _card('Scrobbling', _scrobblingCard()),
      _card('App icon', const [AppIconPicker()]),
              _card('Delete the account', _deleteCard(profile)),
            ],
            FutureBuilder<Release?>(
              future: widget.update,
              builder: (context, newer) => Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  newer.data != null
                      ? 'Noctorium Account ${widget.deps.versionLabel} · ${newer.data!.version} is out'
                      : 'Noctorium Account ${widget.deps.versionLabel}',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Night.faint, fontSize: 12),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    final account = _account;
    return Row(
      children: [
        CircleAvatar(
          radius: 26,
          backgroundColor: Night.raised,
          foregroundImage: account?.avatarUrl != null ? NetworkImage(account!.avatarUrl!) : null,
          child: account == null ? const Mark(size: 30) : Text(account.displayName.characters.first.toUpperCase(), style: const TextStyle(fontSize: 22)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(account?.displayName ?? 'Your account', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold), maxLines: 1, overflow: TextOverflow.ellipsis),
              if (account != null && account.email.isNotEmpty) Text(account.email, style: const TextStyle(color: Night.subtext)),
            ],
          ),
        ),
        TextButton(onPressed: () => widget.onSignedOut(), child: const Text('Sign out')),
      ],
    );
  }

  Widget _card(String title, List<Widget> body, {String? detail}) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Material(
          color: Night.card,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  Expanded(child: Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600))),
                  if (detail != null) Text(detail, style: TextStyle(color: Night.faint)),
                ]),
                const SizedBox(height: 10),
                ...body,
              ],
            ),
          ),
        ),
      );

  Widget _heading(String text) => Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 6),
        child: Text(text, style: const TextStyle(fontWeight: FontWeight.w600)),
      );

  Widget _note(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text, style: const TextStyle(color: Night.subtext, fontSize: 13)),
      );

  Widget _field(TextEditingController controller, String label, {bool secret = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(controller: controller, obscureText: secret, decoration: InputDecoration(labelText: label, filled: true, fillColor: Night.raised)),
      );

  /// The proof a change of email, password or deleting asks for.
  List<Widget> _proof(Profile profile) => [
        if (profile.hasPassword) _field(_current, 'Your current password', secret: true),
        if (profile.asksForCode) _field(_code, 'Two-step code'),
      ];

  Widget _buttons(List<Widget> buttons) => Wrap(spacing: 8, runSpacing: 8, children: buttons);

  Widget _quiet(String label, VoidCallback? onPressed) => OutlinedButton(onPressed: _busy ? null : onPressed, child: Text(label));

  Widget _main(String label, VoidCallback? onPressed) => FilledButton(onPressed: _busy ? null : onPressed, child: Text(label));

  List<Widget> _profileCard(Profile profile) => [
        _heading('Picture'),
        _buttons([
          _quiet('Choose a picture…', () async {
            final jpeg = await widget.pickPicture();
            if (jpeg != null) await _change('POST', '/api/account/avatar', jpeg: jpeg);
          }),
          if (profile.discord) _quiet("Use Discord's", () => _profileAction('avatar-discord')),
          if (profile.telegram) _quiet("Use Telegram's", () => _profileAction('avatar-telegram')),
          if (_account?.avatarUrl != null) _quiet('Remove', () => _profileAction('avatar-remove')),
        ]),
        const SizedBox(height: 14),
        _field(_name, 'Name'),
        Align(alignment: Alignment.centerLeft, child: _main('Save name', () => _profileAction('name', {'name': _name.text.trim()}))),
        const SizedBox(height: 18),
        _field(_email, 'New email'),
        _field(_password, 'New password', secret: true),
        _field(_confirm, 'The new password again', secret: true),
        ..._proof(profile),
        _note('Changing the email or the password signs out your other devices; this one stays signed in.'),
        _buttons([
          _main('Change email', () => _profileAction('email', {'email': _email.text.trim(), 'password': _current.text, 'code': _codeOrNull})),
          _main(profile.hasPassword ? 'Change password' : 'Set a password', () {
            if (_password.text != _confirm.text) {
              _say('The two passwords are not the same.', true);
              return;
            }
            _profileAction('password', {'current': _current.text, 'password': _password.text, 'code': _codeOrNull});
          }),
        ]),
      ];

  List<Widget> _peopleCard(Profile profile) => [
        _field(_username, 'Username'),
        Align(
          alignment: Alignment.centerLeft,
          child: _main('Save username', () => _profileAction('username', {'username': _username.text.trim()})),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Private profile'),
          subtitle: Text(
            profile.private ? 'Only friends see the rest of your profile. People can still find you.' : 'Public: everyone on Noctorium sees your profile.',
            style: const TextStyle(color: Night.subtext, fontSize: 13),
          ),
          value: profile.private,
          onChanged: _busy ? null : (private) => _profileAction('privacy', {'private': private}),
        ),
        const SizedBox(height: 8),
        PeopleFinder(
          ask: (path, [body]) => _service.call(_token, body == null ? 'GET' : 'POST', path, body: body),
          counts: profile.people,
          onChanged: _read,
        ),
      ];

  List<Widget> _twoStepCard(Profile profile) => [
        if (_backupCodes case final codes?) ...[
          _note('Your backup codes. Keep them somewhere safe: each works once, and they are not shown again.'),
          SelectableText(codes.join('   '), style: const TextStyle(fontFamily: 'monospace', fontSize: 15)),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(onPressed: () => Clipboard.setData(ClipboardData(text: codes.join('\n'))), child: const Text('Copy them')),
          ),
        ],
        _heading('Authenticator app'),
        if (_totpSecret case final secret?) ...[
          _note('Scan this with your authenticator app, or type the key into it, then enter the code it shows.'),
          if (_totpQr case final qr?) Center(child: Image.memory(Uint8List.fromList(qr), width: 200, height: 200, filterQuality: FilterQuality.none)),
          SelectableText(secret, style: const TextStyle(fontFamily: 'monospace')),
          const SizedBox(height: 8),
          _field(_code, 'The code it shows'),
          Align(
            alignment: Alignment.centerLeft,
            child: _main('Turn on', () => _security('totp-confirm', {'code': _code.text.trim()}, (answer) => _gotBackupCodes(answer))),
          ),
        ] else if (profile.totp) ...[
          _note('On. Signing in asks for a code from your authenticator.'),
          _field(_code, 'Authenticator code'),
          _buttons([
            _quiet('Turn off', () => _security('totp-off', {'code': _code.text.trim()})),
            _quiet('New backup codes', () => _security('backup-new', {'code': _code.text.trim()}, (answer) => _gotBackupCodes(answer))),
          ]),
        ] else
          Align(
            alignment: Alignment.centerLeft,
            child: _quiet('Set up an authenticator…', () => _security('totp-start', {}, (answer) {
              final qr = answer['qr'];
              setState(() {
                _totpSecret = answer['secret'] as String? ?? '';
                _totpQr = qr is String && qr.contains('base64,') ? base64Decode(qr.split('base64,').last) : null;
              });
            })),
          ),
        const SizedBox(height: 12),
        _heading('Codes on Telegram'),
        if (!profile.telegram) ...[
          _note('Link Telegram to your account on account.noctorium.xyz first, under Ways to sign in.'),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => widget.deps.openLink(Uri.parse('https://account.noctorium.xyz/dashboard')),
              child: const Text('Open account.noctorium.xyz'),
            ),
          ),
        ] else if (profile.telegramCodes) ...[
          _note('On. Signing in can ask for a code sent to you on Telegram.'),
          if (!profile.totp) _field(_code, 'Telegram code'),
          Align(alignment: Alignment.centerLeft, child: _quiet('Turn off', () => _security('telegram-off', {'code': _code.text.trim()}))),
        ] else ...[
          if (!profile.totp && _totpSecret == null) _field(_code, 'The code Telegram sent'),
          _buttons([
            _quiet('Send me a code', () => _security('telegram-send')),
            _quiet('Turn on with that code', () => _security('telegram-on', {'code': _code.text.trim()})),
          ]),
        ],
      ];

  void _gotBackupCodes(Map<String, dynamic> answer) {
    final codes = answer['backupCodes'];
    setState(() {
      _totpSecret = null;
      _totpQr = null;
      _backupCodes = codes is List ? codes.whereType<String>().toList() : null;
    });
  }

  List<Widget> _scrobblingCard() {
    String? linked(String site) => (_scrobblers[site] is Map) ? _scrobblers[site]['username'] as String? : null;
    final lastFm = linked('lastfm');
    final listenBrainz = linked('listenbrainz');
    return [
      _note('Every Noctorium signed in to this account scrobbles to these.'),
      _heading('Last.fm'),
      if (lastFm != null)
        Row(children: [
          Expanded(child: Text('Linked as $lastFm', style: const TextStyle(color: Night.subtext))),
          _quiet('Unlink', () => _change('DELETE', '/api/scrobblers/lastfm')),
        ])
      else ...[
        _note('Not linked. Last.fm is linked through its own sign-in page, on the website.'),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => widget.deps.openLink(Uri.parse('https://account.noctorium.xyz/dashboard')),
            child: const Text('Link Last.fm on account.noctorium.xyz'),
          ),
        ),
      ],
      _heading('ListenBrainz'),
      if (listenBrainz != null)
        Row(children: [
          Expanded(child: Text('Linked as $listenBrainz', style: const TextStyle(color: Night.subtext))),
          _quiet('Unlink', () => _change('DELETE', '/api/scrobblers/listenbrainz')),
        ])
      else ...[
        _note('Find your user token on listenbrainz.org, under Settings.'),
        _field(_listenBrainz, 'ListenBrainz user token', secret: true),
        Align(
          alignment: Alignment.centerLeft,
          child: _main('Link', () => _change('PUT', '/api/scrobblers/listenbrainz', body: {'token': _listenBrainz.text.trim()})),
        ),
      ],
    ];
  }

  List<Widget> _deleteCard(Profile profile) => [
        _note('Deletes the account, your listening history and statistics, and every sign-in, for good. It cannot be undone.'),
        _field(_delete, 'Type "$deletePhrase" to confirm'),
        ..._proof(profile),
        Align(
          alignment: Alignment.centerLeft,
          child: ListenableBuilder(
            listenable: _delete,
            builder: (context, _) => OutlinedButton(
              style: OutlinedButton.styleFrom(foregroundColor: Night.error, side: const BorderSide(color: Night.error)),
              onPressed: _busy || _delete.text.trim().toLowerCase() != deletePhrase
                  ? null
                  : () => _profileAction('delete', {'confirm': _delete.text.trim(), 'password': _current.text, 'code': _codeOrNull}),
              child: const Text('Delete my account'),
            ),
          ),
        ),
      ];
}
