import 'package:shared_preferences/shared_preferences.dart';

const key = 'luna.v3';
Future<String> readVault() async =>
    await SharedPreferencesAsync().getString(key) ?? '';
Future<bool> writeVault(String before, String after) async {
  if (await readVault() != before) return false;
  await SharedPreferencesAsync().setString(key, after);
  return true;
}
