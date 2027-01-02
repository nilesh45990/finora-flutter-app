import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Names used before the product was renamed. Only this migration uses them.
const _oldKeyPrefix = 'finora.';
const _newKeyPrefix = 'hisabniti.';
const _oldVaultPrefix = 'finora-vault-';
const _newVaultPrefix = 'hisabniti-vault-';
const _vaultExtension = '.db';
const _completedKey = 'hisabniti.storageRename.completed';
const _storage = FlutterSecureStorage();

/// Moves data saved under the old product name to the current names, so an
/// update keeps the session, PIN, settings and offline vaults.
///
/// Must finish before anything else reads storage. Old entries are deleted only
/// after every copy succeeds, so an interrupted run continues on next launch.
Future<void> migrateRenamedStorage() async {
  final prefs = await SharedPreferences.getInstance();
  if (prefs.getBool(_completedKey) ?? false) return;

  final oldSecureKeys = await _copySecureValues();
  final oldPreferenceKeys = await _copyPreferences(prefs);
  if (!kIsWeb) await _renameVaults();

  for (final key in oldSecureKeys) {
    await _storage.delete(key: key);
  }
  for (final key in oldPreferenceKeys) {
    await _requireSaved(prefs.remove(key));
  }
  await _requireSaved(prefs.setBool(_completedKey, true));
}

String _renamed(String key) => key.replaceFirst(_oldKeyPrefix, _newKeyPrefix);

Future<List<String>> _copySecureValues() async {
  final values = await _storage.readAll();
  final oldKeys = values.keys
      .where((key) => key.startsWith(_oldKeyPrefix))
      .toList();
  for (final key in oldKeys) {
    final target = _renamed(key);
    await _storage.write(key: target, value: values[key]);
    // Losing a vault key would make that vault unreadable, so check each copy.
    if (await _storage.read(key: target) != values[key]) {
      throw StateError('A saved credential could not be moved.');
    }
  }
  return oldKeys;
}

Future<List<String>> _copyPreferences(SharedPreferences prefs) async {
  final oldKeys = prefs
      .getKeys()
      .where((key) => key.startsWith(_oldKeyPrefix))
      .toList();
  for (final key in oldKeys) {
    final target = _renamed(key);
    final value = prefs.get(key);
    await _requireSaved(switch (value) {
      final bool value => prefs.setBool(target, value),
      final int value => prefs.setInt(target, value),
      final double value => prefs.setDouble(target, value),
      final String value => prefs.setString(target, value),
      final List<Object?> value => prefs.setStringList(
        target,
        value.cast<String>(),
      ),
      _ => throw StateError('A saved setting has an unknown type.'),
    });
  }
  return oldKeys;
}

Future<void> _requireSaved(Future<bool> change) async {
  if (!await change) throw StateError('A saved setting could not be moved.');
}

Future<void> _renameVaults() async {
  final directory = await getApplicationSupportDirectory();
  if (!await directory.exists()) return;
  final files = [
    await for (final entry in directory.list())
      if (entry is File && _fileName(entry).startsWith(_oldVaultPrefix)) entry,
  ];
  // Move SQLite's journal files before their database, which needs them to
  // recover from an unfinished write.
  files.sort((a, b) => _databaseLast(a).compareTo(_databaseLast(b)));
  for (final file in files) {
    final name = _fileName(file).replaceFirst(_oldVaultPrefix, _newVaultPrefix);
    await file.rename('${directory.path}/$name');
  }
}

String _fileName(File file) => file.uri.pathSegments.last;

int _databaseLast(File file) => file.path.endsWith(_vaultExtension) ? 1 : 0;
