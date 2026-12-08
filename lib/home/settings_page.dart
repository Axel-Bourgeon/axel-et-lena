import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../apps/registry.dart';
import '../core/settings.dart';
import '../core/together.dart';
import '../couple/cloud.dart';

const String kAppVersion = '0.1.0';

class SettingsPage extends StatefulWidget {
  const SettingsPage(this.settings, {super.key});

  final AppSettings settings;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final TextEditingController _discordController;

  @override
  void initState() {
    super.initState();
    _discordController =
        TextEditingController(text: widget.settings.discordServerId);
  }

  @override
  void dispose() {
    _discordController.dispose();
    super.dispose();
  }

  Widget _sectionTitle(BuildContext context, String text) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 28, 0, 12),
      child: Text(
        text,
        style: theme.textTheme.titleMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppSettings settings = widget.settings;
    final ThemeData theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Réglages')),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: settings,
          builder: (BuildContext context, Widget? child) {
            final List<SubApp> hiddenApps = buildRegistry()
                .where((SubApp a) => settings.isHidden(a.id))
                .toList();

            return ListView(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
              children: <Widget>[
                _sectionTitle(context, 'Ce téléphone est celui de'),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<Person>(
                    showSelectedIcon: false,
                    emptySelectionAllowed: true,
                    segments: <ButtonSegment<Person>>[
                      for (final Person p in Person.values)
                        ButtonSegment<Person>(value: p, label: Text(p.label)),
                    ],
                    selected: <Person>{if (settings.me != null) settings.me!},
                    onSelectionChanged: (Set<Person> selection) {
                      if (selection.isNotEmpty) settings.setMe(selection.first);
                    },
                  ),
                ),
                _sectionTitle(context, 'Notre espace'),
                const _CoupleSpace(),
                _sectionTitle(context, 'Bébé'),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.child_friendly_outlined),
                  title: Text(settings.babyBirth == null
                      ? 'Naissance'
                      : '${settings.babyName.isEmpty ? 'Bébé' : settings.babyName} est né·e'),
                  subtitle: Text(settings.babyBirth == null
                      ? 'Le jour J : prénom, date et heure (le bandeau affichera son âge)'
                      : 'Le ${longDateLabel(settings.babyBirth!)} à ${timeLabel(settings.babyBirth!)}'),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: () => showDialog<void>(context: context, builder: (_) => _BirthDialog(settings)),
                ),
                _sectionTitle(context, 'Thème'),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<ThemeMode>(
                    showSelectedIcon: false,
                    segments: const <ButtonSegment<ThemeMode>>[
                      ButtonSegment<ThemeMode>(
                        value: ThemeMode.system,
                        label: Text('Système'),
                      ),
                      ButtonSegment<ThemeMode>(
                        value: ThemeMode.light,
                        label: Text('Clair'),
                      ),
                      ButtonSegment<ThemeMode>(
                        value: ThemeMode.dark,
                        label: Text('Sombre'),
                      ),
                    ],
                    selected: <ThemeMode>{settings.themeMode},
                    onSelectionChanged: (Set<ThemeMode> selection) {
                      if (selection.isNotEmpty) {
                        settings.setThemeMode(selection.first);
                      }
                    },
                  ),
                ),
                _sectionTitle(context, 'Couleur'),
                Wrap(
                  spacing: 14,
                  runSpacing: 14,
                  children: <Widget>[
                    for (final Color color in kSeedChoices)
                      _ColorDot(
                        color: color,
                        selected: color.toARGB32() == settings.seedColor,
                        onTap: () => settings.setSeedColor(color.toARGB32()),
                      ),
                  ],
                ),
                _sectionTitle(context, 'Discord'),
                TextField(
                  controller: _discordController,
                  keyboardType: TextInputType.number,
                  inputFormatters: <TextInputFormatter>[
                    FilteringTextInputFormatter.digitsOnly,
                  ],
                  decoration: const InputDecoration(
                    labelText: 'Identifiant du serveur',
                    border: OutlineInputBorder(),
                    helperMaxLines: 4,
                    helperText: 'Discord → Paramètres → Avancés → Mode '
                        'développeur, puis appui long sur le serveur → '
                        "Copier l'identifiant",
                  ),
                  onChanged: (String value) {
                    settings.setDiscordServerId(value);
                  },
                ),
                _sectionTitle(context, 'Agenda'),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<CalendarApp>(
                    showSelectedIcon: false,
                    segments: <ButtonSegment<CalendarApp>>[
                      for (final CalendarApp c in CalendarApp.values)
                        ButtonSegment<CalendarApp>(
                          value: c,
                          label: Text(c.label),
                        ),
                    ],
                    selected: <CalendarApp>{settings.calendarApp},
                    onSelectionChanged: (Set<CalendarApp> selection) {
                      if (selection.isNotEmpty) {
                        settings.setCalendarApp(selection.first);
                      }
                    },
                  ),
                ),
                _sectionTitle(context, 'Tuiles masquées'),
                if (hiddenApps.isEmpty)
                  Text(
                    'Aucune tuile masquée.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  )
                else
                  for (final SubApp app in hiddenApps)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(app.icon),
                      title: Text(app.title),
                      subtitle: Text(app.category.label),
                      trailing: TextButton(
                        onPressed: () => settings.showTile(app.id),
                        child: const Text('Afficher'),
                      ),
                    ),
                _sectionTitle(context, 'À propos'),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.info_outline),
                  title: const Text('Axel & Léna'),
                  subtitle: const Text('Version $kAppVersion'),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Code de l'espace partagé, pour relier un téléphone réinstallé.
/// Prénom, date et heure de naissance du bébé.
class _BirthDialog extends StatefulWidget {
  const _BirthDialog(this.settings);

  final AppSettings settings;

  @override
  State<_BirthDialog> createState() => _BirthDialogState();
}

class _BirthDialogState extends State<_BirthDialog> {
  late final TextEditingController _name = TextEditingController(text: widget.settings.babyName);
  late DateTime _at = widget.settings.babyBirth ?? DateTime.now();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final DateTime now = DateTime.now();
    final DateTime? d = await showDatePicker(
      context: context,
      initialDate: _at.isAfter(now) ? now : _at,
      firstDate: DateTime(2026, 9),
      lastDate: now,
    );
    if (d != null) setState(() => _at = DateTime(d.year, d.month, d.day, _at.hour, _at.minute));
  }

  Future<void> _pickTime() async {
    final TimeOfDay? t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_at));
    if (t != null) setState(() => _at = DateTime(_at.year, _at.month, _at.day, t.hour, t.minute));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Naissance'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: <Widget>[
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(border: OutlineInputBorder(), labelText: 'Prénom'),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(onPressed: _pickDate, icon: const Icon(Icons.event), label: Text(longDateLabel(_at))),
        const SizedBox(height: 8),
        OutlinedButton.icon(onPressed: _pickTime, icon: const Icon(Icons.schedule), label: Text(timeLabel(_at))),
      ]),
      actions: <Widget>[
        if (widget.settings.babyBirth != null)
          TextButton(
            onPressed: () {
              widget.settings.setBaby(null, '');
              Navigator.of(context).pop();
            },
            child: const Text('Effacer'),
          ),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Annuler')),
        FilledButton(
          onPressed: () {
            widget.settings.setBaby(_at, _name.text);
            Navigator.of(context).pop();
          },
          child: const Text('Enregistrer'),
        ),
      ],
    );
  }
}

class _CoupleSpace extends StatelessWidget {
  const _CoupleSpace();

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return FutureBuilder<CoupleCloud?>(
      future: CoupleCloud.configured ? CoupleCloud.instance() : Future<CoupleCloud?>.value(),
      builder: (BuildContext context, AsyncSnapshot<CoupleCloud?> snap) {
        final String? code = snap.data?.coupleId;
        if (code == null) {
          return Text(
            snap.connectionState == ConnectionState.waiting
                ? '…'
                : 'Pas encore relié : ouvre Messages, Bébé agenda ou Notes.',
            style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          );
        }
        return ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.link),
          title: Text('${code.substring(0, 5)} ${code.substring(5)}',
              style: theme.textTheme.titleMedium?.copyWith(letterSpacing: 2, fontWeight: FontWeight.w700)),
          subtitle: const Text('À saisir sur un téléphone réinstallé (« J\'ai un code »)'),
          trailing: IconButton(
            tooltip: 'Copier',
            icon: const Icon(Icons.copy),
            onPressed: () => Clipboard.setData(ClipboardData(text: code)),
          ),
        );
      },
    );
  }
}

class _ColorDot extends StatelessWidget {
  const _ColorDot({
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: 'Couleur',
      child: InkResponse(
        onTap: onTap,
        radius: 28,
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color,
            border: Border.all(
              color: selected ? scheme.onSurface : Colors.transparent,
              width: 2.5,
            ),
          ),
          child: selected
              ? const Icon(Icons.check, color: Colors.white, size: 22)
              : null,
        ),
      ),
    );
  }
}
