/// People, on the account page: finding others by username, following them, and friends -- two people who follow each
/// other. The words are every Noctorium's.
library;

import 'package:flutter/material.dart';

import '../service.dart';
import '../theme.dart';

class Person {
  Person.fromJson(Map<String, dynamic> said)
      : username = said['username'] as String? ?? '',
        name = said['name'] as String? ?? '',
        avatarUrl = said['avatarUrl'] as String?,
        private = said['private'] == true,
        following = said['following'] == true,
        followsYou = said['followsYou'] == true,
        friends = said['friends'] == true,
        visible = said['visible'] != false,
        followers = said['followers'] as int?,
        followed = said['followed'] as int? ?? 0;

  final String username;
  final String name;
  final String? avatarUrl;
  final bool private, following, followsYou, friends, visible;
  final int? followers;
  final int followed;

  String get line => '@$username${friends ? ' · Friends' : followsYou ? ' · Follows you' : private ? ' · Private' : ''}';
  String get followLabel => following ? 'Following' : followsYou ? 'Follow back' : 'Follow';
  String get about => !visible
      ? 'This account is private. Follow each other to be friends and see the rest.'
      : followers == null
          ? ''
          : '$followers follower${followers == 1 ? '' : 's'} · follows $followed';
}

/// Asks the account service, with whatever sign-in there is now; [body] makes it a change.
typedef Ask = Future<Map<String, dynamic>> Function(String path, [Map<String, Object?>? body]);

class PeopleFinder extends StatefulWidget {
  const PeopleFinder({super.key, required this.ask, required this.counts, required this.onChanged});

  final Ask ask;

  /// How many friends, followers and following there are.
  final Map<String, int> counts;
  final Future<void> Function() onChanged;

  @override
  State<PeopleFinder> createState() => _PeopleFinderState();
}

class _PeopleFinderState extends State<PeopleFinder> with AutomaticKeepAliveClientMixin {
  final _query = TextEditingController();
  String _list = 'friends';
  bool _searching = false;
  List<Person> _found = [];
  Person? _opened;
  bool _loading = false;
  String? _problem;
  int _asked = 0;

  /// A search stays while the page is scrolled away from it.
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  /// Looks for what is typed, or with nothing typed shows the list.
  Future<void> _load() async {
    final typed = _query.text.trim();
    final mine = ++_asked;
    setState(() {
      // A letter is not a search.
      _searching = typed.replaceFirst('@', '').length >= 2;
      _found = [];
      _opened = null;
      _problem = null;
      _loading = true;
    });
    final path = _searching ? '/api/people?q=${Uri.encodeQueryComponent(typed)}' : '/api/people?list=$_list';
    final answer = await _try(() => widget.ask(path));
    // An older asking's answer is let go.
    if (!mounted || mine != _asked) return;
    final people = answer?['people'];
    setState(() {
      _loading = false;
      _found = people is List ? people.whereType<Map<String, dynamic>>().map(Person.fromJson).toList() : [];
    });
  }

  Future<Map<String, dynamic>?> _try(Future<Map<String, dynamic>> Function() work) async {
    try {
      return await work();
    } on ServiceException catch (problem) {
      if (mounted) setState(() => _problem = problem.message);
      return null;
    }
  }

  Future<Person?> _person(String username, [Map<String, Object?>? body]) async {
    final answer = await _try(() => widget.ask('/api/people/${Uri.encodeComponent(username)}', body));
    final person = answer?['person'];
    return mounted && person is Map<String, dynamic> ? Person.fromJson(person) : null;
  }

  Future<void> _open(String username) async {
    final mine = _asked;
    final person = await _person(username);
    if (person != null && mounted && mine == _asked) setState(() => _opened = person);
  }

  Future<void> _act(String username, String action) async {
    final now = await _person(username, {'action': action});
    if (now == null || !mounted) return;
    setState(() {
      _problem = null;
      _found = [for (final p in _found) p.username == now.username ? now : p];
      if (_opened?.username == now.username) _opened = now;
    });
    await widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final nobody = _searching
        ? 'Nobody by that name.'
        : _list == 'friends'
            ? 'No friends yet. Follow somebody; when they follow you back, they are here.'
            : 'Nobody yet.';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(
        controller: _query,
        autocorrect: false,
        textInputAction: TextInputAction.search,
        onSubmitted: (_) => _load(),
        decoration: InputDecoration(
          labelText: 'Find people by username or name',
          filled: true,
          fillColor: Night.raised,
          suffixIcon: IconButton(icon: const Icon(Icons.search), tooltip: 'Find', onPressed: _load),
        ),
      ),
      const SizedBox(height: 10),
      Wrap(spacing: 8, children: [
        for (final list in const ['friends', 'followers', 'following'])
          ChoiceChip(
            label: Text('${list[0].toUpperCase()}${list.substring(1)} ${widget.counts[list] ?? 0}'),
            selected: !_searching && _list == list,
            onSelected: (_) {
              _query.clear();
              _list = list;
              _load();
            },
          ),
      ]),
      if (_problem case final problem?) Text(problem, style: const TextStyle(color: Night.error)),
      if (_opened case final person?) _row(person, opened: true),
      for (final person in _found) _row(person),
      if (_loading)
        const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator()))
      else if (_found.isEmpty && _problem == null)
        Padding(padding: const EdgeInsets.only(top: 8), child: Text(nobody, style: const TextStyle(color: Night.subtext, fontSize: 13))),
    ]);
  }

  Widget _row(Person person, {bool opened = false}) => ListTile(
        contentPadding: EdgeInsets.zero,
        onTap: () => opened ? setState(() => _opened = null) : _open(person.username),
        leading: CircleAvatar(
          radius: opened ? 26 : 20,
          backgroundColor: Night.raised,
          foregroundImage: person.avatarUrl == null ? null : NetworkImage(person.avatarUrl!),
          child: Text(person.name.isEmpty ? '?' : person.name.characters.first.toUpperCase()),
        ),
        title: Text(person.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(person.line, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Night.subtext)),
          if (opened && person.about.isNotEmpty) Text(person.about, style: const TextStyle(color: Night.subtext)),
          if (opened && person.followsYou)
            TextButton(
              style: TextButton.styleFrom(foregroundColor: Night.error, padding: EdgeInsets.zero),
              onPressed: () => _act(person.username, 'remove'),
              child: const Text('Remove follower'),
            ),
        ]),
        trailing: person.following
            ? OutlinedButton(onPressed: () => _act(person.username, 'unfollow'), child: Text(person.followLabel))
            : FilledButton(onPressed: () => _act(person.username, 'follow'), child: Text(person.followLabel)),
      );
}
