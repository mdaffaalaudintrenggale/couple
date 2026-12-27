import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:couple_locator/models/couple.dart';
import 'package:couple_locator/models/member_location.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MemberLocation.fromMap', () {
    test('membaca field lengkap', () {
      final DateTime updated = DateTime(2026, 5, 1, 10, 30);
      final DateTime changed = DateTime(2026, 5, 1, 10, 31);
      final MemberLocation location = MemberLocation.fromMap(
        'uid-a',
        <String, dynamic>{
          'name': 'Ayu',
          'sharing': true,
          'lat': -6.2088,
          'lng': 106.8456,
          'accuracy': 12.5,
          'updatedAt': Timestamp.fromDate(updated),
          'sharingChangedAt': Timestamp.fromDate(changed),
        },
      );

      expect(location.uid, 'uid-a');
      expect(location.name, 'Ayu');
      expect(location.sharing, isTrue);
      expect(location.hasPosition, isTrue);
      expect(location.lat, closeTo(-6.2088, 1e-9));
      expect(location.lng, closeTo(106.8456, 1e-9));
      expect(location.accuracy, 12.5);
      expect(location.updatedAt, updated);
      expect(location.sharingChangedAt, changed);
    });

    test('nilai default aman untuk data kosong', () {
      final MemberLocation location = MemberLocation.fromMap(
        'uid-b',
        <String, dynamic>{},
      );
      expect(location.uid, 'uid-b');
      expect(location.name, 'Pasangan');
      expect(location.sharing, isFalse);
      expect(location.hasPosition, isFalse);
      expect(location.lat, isNull);
      expect(location.lng, isNull);
      expect(location.accuracy, isNull);
      expect(location.updatedAt, isNull);
      expect(location.sharingChangedAt, isNull);
    });

    test('angka integer tetap terbaca sebagai double', () {
      final MemberLocation location = MemberLocation.fromMap(
        'uid-c',
        <String, dynamic>{
          'sharing': false,
          'lat': -7,
          'lng': 110,
          'accuracy': 5,
        },
      );
      expect(location.lat, -7.0);
      expect(location.lng, 110.0);
      expect(location.accuracy, 5.0);
      expect(location.hasPosition, isTrue);
    });

    test('hanya lat tanpa lng dianggap belum punya posisi', () {
      final MemberLocation location = MemberLocation.fromMap(
        'uid-d',
        <String, dynamic>{'lat': -6.2},
      );
      expect(location.hasPosition, isFalse);
    });
  });

  group('Couple.fromMap', () {
    final DateTime created = DateTime(2026, 4, 20, 8, 0);

    Map<String, dynamic> raw() => <String, dynamic>{
      'members': <String>['uid-a', 'uid-b'],
      'names': <String, String>{'uid-a': 'Ayu', 'uid-b': 'Bima'},
      'status': 'active',
      'createdBy': 'uid-a',
      'pairCode': 'ABC234',
      'createdAt': Timestamp.fromDate(created),
      'endedBy': null,
      'endedAt': null,
    };

    test('membaca data pasangan aktif', () {
      final Couple couple = Couple.fromMap('cid-1', raw());
      expect(couple.id, 'cid-1');
      expect(couple.members, <String>['uid-a', 'uid-b']);
      expect(couple.status, 'active');
      expect(couple.isActive, isTrue);
      expect(couple.createdAt, created);
      expect(couple.endedAt, isNull);
      expect(couple.endedBy, isNull);
      expect(couple.partnerOf('uid-a'), 'uid-b');
      expect(couple.partnerOf('uid-b'), 'uid-a');
      expect(couple.nameOf('uid-a'), 'Ayu');
      expect(couple.nameOf('uid-b'), 'Bima');
    });

    test('nama tidak dikenal memakai fallback', () {
      final Couple couple = Couple.fromMap('cid-1', raw());
      expect(couple.nameOf('uid-x'), 'Pasangan');
      expect(couple.partnerOf('uid-x'), 'uid-a');
    });

    test('pasangan yang sudah diakhiri', () {
      final DateTime ended = DateTime(2026, 4, 21, 9, 0);
      final Map<String, dynamic> data = raw()
        ..['status'] = 'ended'
        ..['endedBy'] = 'uid-b'
        ..['endedAt'] = Timestamp.fromDate(ended);

      final Couple couple = Couple.fromMap('cid-1', data);
      expect(couple.isActive, isFalse);
      expect(couple.endedBy, 'uid-b');
      expect(couple.endedAt, ended);
    });

    test('data minimal tidak melempar error', () {
      final Couple couple = Couple.fromMap('cid-2', <String, dynamic>{});
      expect(couple.members, isEmpty);
      expect(couple.names, isEmpty);
      expect(couple.status, 'ended');
      expect(couple.isActive, isFalse);
      expect(couple.createdAt, isNull);
      expect(couple.partnerOf('uid-a'), '');
      expect(couple.nameOf('uid-a'), 'Pasangan');
    });
  });
}
