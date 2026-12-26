//database_sessions_helper.dart
import 'package:sqlite3/sqlite3.dart';

class Sessions {
  final Database _db;

  Sessions(this._db);

  static void initTable(Database db) {
    db.execute('''
      CREATE TABLE IF NOT EXISTS sessions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        token TEXT UNIQUE NOT NULL,
        user_id TEXT NOT NULL,
        device_name TEXT NOT NULL,
        ip_address TEXT NOT NULL,
        expires_at DATETIME NOT NULL,
        FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE
      );
    ''');

    db.execute('''
      CREATE TRIGGER IF NOT EXISTS after_user_soft_delete
      AFTER UPDATE OF deleted_since ON users
      FOR EACH ROW
      WHEN NEW.deleted_since IS NOT NULL
      BEGIN
          DELETE FROM sessions WHERE user_id = OLD.id;
      END;
    ''');
  }

  bool create(String userId, String userIp, String deviceName, String token, DateTime expiresAt) {
    final stmt = _db.prepare(
      'INSERT INTO sessions (token, user_id, user_ip, user_name, expires_at) VALUES (?, ?, ?, ?, ?)'
    );
    try {
      stmt.execute([token, userId, userIp, deviceName, expiresAt.toIso8601String()]);
      return true;
    } catch(e) {
      print('Session creation error:\n$e');
      return false;
    } finally {
      stmt.close();
    }
  }

  bool delete(int sessionId) {
    final stmt = _db.prepare(
      'DELETE FROM sessions WHERE id = ?'
    );
    try {
      stmt.execute([sessionId]);
      
      if(_db.updatedRows == 1) {
        return true;
      } else {
        print('Warning no such session_id: $sessionId');
        return false;
      }
    } catch(e) {
      print('User deletion error:\n$e');
      return false;
    } finally {
      stmt.close();
    }
  }

  int deleteExpired() {
    try {
      _db.execute(
        'DELETE FROM sessions WHERE expires_at < CURRENT_TIMESTAMP',
      );
      return _db.updatedRows;
    } catch(e) {
      print('Error. Deletion expired sessions error:\n$e');
      return -1;
    }
  }

  Row? findByToken(String token) {
    final stmt = _db.prepare(
      'SELECT * FROM sessions WHERE token = ? LIMIT 1'
    );
    try {
      final ResultSet result = stmt.select([token]);
      if(result.isEmpty) { return null; }
      else { return result.first; }
    } catch(e) {
      print('Cannot find token $token:\n$e');
      return null;
    } finally {
      stmt.close();
    }
  }
}