/* eslint-disable no-console */
// Uji aturan keamanan Firestore Couple Locator terhadap emulator.
// Dijalankan dengan: firebase emulators:exec --only firestore --project demo-couple-locator-rules "node rules_test.mjs"
import { readFileSync } from 'node:fs';
import {
  initializeTestEnvironment,
  assertSucceeds,
  assertFails,
} from '@firebase/rules-unit-testing';
import {
  doc,
  getDoc,
  setDoc,
  updateDoc,
  deleteDoc,
  collection,
  addDoc,
  getDocs,
  serverTimestamp,
  writeBatch,
  runTransaction,
  query,
  orderBy,
  limit,
  Timestamp,
} from 'firebase/firestore';

const RULES = readFileSync(new URL('../firestore.rules', import.meta.url), 'utf8');

let testEnv;
let aliceDb;
let bobDb;
let carolDb;
let anonDb;

const ALICE = { uid: 'alice', name: 'Ayu', email: 'alice@test.dev' };
const BOB = { uid: 'bob', name: 'Bima', email: 'bob@test.dev' };
const CAROL = { uid: 'carol', name: 'Citra', email: 'carol@test.dev' };

const dbOf = (user) => (user.uid === 'alice' ? aliceDb : user.uid === 'bob' ? bobDb : carolDb);

async function createProfile(user, overrides = {}) {
  await assertSucceeds(
    setDoc(doc(dbOf(user), 'users', user.uid), {
      name: user.name,
      email: user.email,
      coupleId: null,
      sharing: false,
      consentAt: null,
      pairCode: null,
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
      ...overrides,
    }),
  );
}

async function makeCode(user, code, previousCode = null) {
  const db = dbOf(user);
  const batch = writeBatch(db);
  if (previousCode) batch.delete(doc(db, 'pairCodes', previousCode));
  batch.set(doc(db, 'pairCodes', code), {
    uid: user.uid,
    name: user.name,
    createdAt: serverTimestamp(),
  });
  batch.update(doc(db, 'users', user.uid), {
    consentAt: serverTimestamp(),
    pairCode: code,
    updatedAt: serverTimestamp(),
  });
  await assertSucceeds(batch.commit());
}

async function joinAs(user, code, options = {}) {
  const db = dbOf(user);
  const coupleId = options.coupleId ?? doc(collection(db, 'couples')).id;
  await runTransaction(db, async (tx) => {
    const codeRef = doc(db, 'pairCodes', code);
    const codeSnap = await tx.get(codeRef);
    if (!codeSnap.exists()) throw new Error(`Kode ${code} tidak ada`);
    const partnerUid = codeSnap.data().uid;
    const partnerName = codeSnap.data().name;
    tx.set(doc(db, 'couples', coupleId), {
      members: [user.uid, partnerUid],
      names: { [user.uid]: user.name, [partnerUid]: partnerName },
      status: 'active',
      createdBy: user.uid,
      pairCode: code,
      createdAt: serverTimestamp(),
      endedBy: null,
      endedAt: null,
    });
    tx.update(doc(db, 'users', user.uid), {
      coupleId,
      pairCode: null,
      consentAt: options.consent ?? serverTimestamp(),
      updatedAt: serverTimestamp(),
    });
    tx.update(doc(db, 'users', partnerUid), {
      coupleId,
      pairCode: null,
      updatedAt: serverTimestamp(),
    });
    tx.delete(codeRef);
  });
  return coupleId;
}

async function pairAliceBob() {
  await createProfile(ALICE);
  await createProfile(BOB);
  await makeCode(ALICE, 'ABC234');
  return joinAs(BOB, 'ABC234');
}

// ---- runner ----
const failures = [];
let passed = 0;

async function test(name, fn) {
  try {
    await testEnv.clearFirestore();
    await fn();
    passed += 1;
    console.log(`  ok    ${name}`);
  } catch (err) {
    failures.push({ name, err });
    const message = String((err && err.message) || err)
      .split('\n')
      .slice(0, 5)
      .join('\n          ');
    console.log(`  FAIL  ${name}\n          ${message}`);
  }
}

async function main() {
  testEnv = await initializeTestEnvironment({
    projectId: 'demo-couple-locator-rules',
    firestore: { host: '127.0.0.1', port: 8080, rules: RULES },
  });

  aliceDb = testEnv.authenticatedContext('alice', { email: ALICE.email }).firestore();
  bobDb = testEnv.authenticatedContext('bob', { email: BOB.email }).firestore();
  carolDb = testEnv.authenticatedContext('carol', { email: CAROL.email }).firestore();
  anonDb = testEnv.unauthenticatedContext().firestore();

  console.log('\n== Profil pengguna ==');

  await test('pemilik bisa membuat profilnya sendiri', async () => {
    await createProfile(ALICE);
    const snap = await assertSucceeds(getDoc(doc(aliceDb, 'users', 'alice')));
    if (!snap.exists()) throw new Error('profil tidak tersimpan');
    if (snap.data().coupleId !== null) throw new Error('coupleId harus null');
  });

  await test('tidak bisa membuat profil untuk orang lain', async () => {
    await assertFails(setDoc(doc(aliceDb, 'users', 'bob'), {
      name: 'Palsu', email: 'palsu@test.dev', coupleId: null, sharing: false,
      consentAt: null, pairCode: null, createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
    }));
  });

  await test('tidak bisa membuat profil dengan email yang bukan milik token', async () => {
    await assertFails(setDoc(doc(aliceDb, 'users', 'alice'), {
      name: 'Ayu', email: 'oranglain@test.dev', coupleId: null, sharing: false,
      consentAt: null, pairCode: null, createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
    }));
  });

  await test('profil tidak bisa dibaca pengguna lain atau tanpa login', async () => {
    await createProfile(ALICE);
    await assertFails(getDoc(doc(bobDb, 'users', 'alice')));
    await assertFails(getDoc(doc(anonDb, 'users', 'alice')));
    await assertFails(getDocs(collection(bobDb, 'users')));
  });

  await test('field identitas (name/email) tidak bisa diubah', async () => {
    await createProfile(ALICE);
    await assertFails(updateDoc(doc(aliceDb, 'users', 'alice'), { name: 'Nama Baru', updatedAt: serverTimestamp() }));
    await assertFails(updateDoc(doc(aliceDb, 'users', 'alice'), { email: 'x@test.dev', updatedAt: serverTimestamp() }));
    await assertFails(updateDoc(doc(aliceDb, 'users', 'alice'), { consentAt: serverTimestamp(), name: 'X', updatedAt: serverTimestamp() }));
  });

  await test('updatedAt wajib waktu server (bukan waktu klien)', async () => {
    await createProfile(ALICE);
    await assertFails(updateDoc(doc(aliceDb, 'users', 'alice'), { sharing: false, updatedAt: Timestamp.now() }));
    await assertSucceeds(updateDoc(doc(aliceDb, 'users', 'alice'), { sharing: false, updatedAt: serverTimestamp() }));
  });

  await test('tidak bisa berbagi (sharing:true) tanpa pasangan', async () => {
    await createProfile(ALICE);
    await assertFails(updateDoc(doc(aliceDb, 'users', 'alice'), { sharing: true, updatedAt: serverTimestamp() }));
  });

  await test('pemilik bisa mengubah sharing saat sudah punya pasangan', async () => {
    await pairAliceBob();
    await assertSucceeds(updateDoc(doc(aliceDb, 'users', 'alice'), { sharing: true, updatedAt: serverTimestamp() }));
    const snap = await assertSucceeds(getDoc(doc(aliceDb, 'users', 'alice')));
    if (snap.data().sharing !== true) throw new Error('sharing harus true');
  });

  await test('tidak bisa mengubah profil orang lain secara langsung', async () => {
    await createProfile(ALICE);
    await createProfile(BOB);
    await assertFails(updateDoc(doc(bobDb, 'users', 'alice'), { sharing: false, updatedAt: serverTimestamp() }));
    await assertFails(updateDoc(doc(bobDb, 'users', 'alice'), { coupleId: 'apa-saja', updatedAt: serverTimestamp() }));
  });

  console.log('\n== Kode undangan ==');

  await test('pemilik bisa membuat kode undangan + mencatat persetujuan', async () => {
    await createProfile(ALICE);
    await makeCode(ALICE, 'ABC234');
    const codeSnap = await assertSucceeds(getDoc(doc(aliceDb, 'pairCodes', 'ABC234')));
    if (!codeSnap.exists() || codeSnap.data().uid !== 'alice') throw new Error('kode tidak tersimpan benar');
    const userSnap = await assertSucceeds(getDoc(doc(aliceDb, 'users', 'alice')));
    if (userSnap.data().pairCode !== 'ABC234') throw new Error('pairCode di profil tidak terisi');
    if (userSnap.data().consentAt === null) throw new Error('consentAt harus terisi');
  });

  await test('membuat kode tanpa memperbarui persetujuan di profil ditolak', async () => {
    await createProfile(ALICE);
    await assertFails(setDoc(doc(aliceDb, 'pairCodes', 'ABC234'), {
      uid: 'alice', name: 'Ayu', createdAt: serverTimestamp(),
    }));
  });

  await test('membuat kode dengan createdAt waktu klien ditolak', async () => {
    await createProfile(ALICE);
    const batch = writeBatch(aliceDb);
    batch.set(doc(aliceDb, 'pairCodes', 'ABC234'), { uid: 'alice', name: 'Ayu', createdAt: Timestamp.now() });
    batch.update(doc(aliceDb, 'users', 'alice'), { consentAt: serverTimestamp(), pairCode: 'ABC234', updatedAt: serverTimestamp() });
    await assertFails(batch.commit());
  });

  await test('kode bisa dibaca pengguna lain yang login, tidak bisa didaftar', async () => {
    await createProfile(ALICE);
    await makeCode(ALICE, 'ABC234');
    await assertSucceeds(getDoc(doc(bobDb, 'pairCodes', 'ABC234')));
    await assertFails(getDoc(doc(anonDb, 'pairCodes', 'ABC234')));
    await assertFails(getDocs(collection(bobDb, 'pairCodes')));
  });

  await test('tidak bisa membuat kode atas nama orang lain', async () => {
    await createProfile(ALICE);
    await createProfile(BOB);
    const batch = writeBatch(bobDb);
    batch.set(doc(bobDb, 'pairCodes', 'XYZ789'), { uid: 'alice', name: 'Ayu', createdAt: serverTimestamp() });
    batch.update(doc(bobDb, 'users', 'bob'), { consentAt: serverTimestamp(), pairCode: 'XYZ789', updatedAt: serverTimestamp() });
    await assertFails(batch.commit());
  });

  await test('kode tidak bisa diubah', async () => {
    await createProfile(ALICE);
    await makeCode(ALICE, 'ABC234');
    await assertFails(updateDoc(doc(aliceDb, 'pairCodes', 'ABC234'), { uid: 'bob' }));
  });

  await test('pemilik bisa mengganti kode lama dengan kode baru', async () => {
    await createProfile(ALICE);
    await makeCode(ALICE, 'ABC234');
    await makeCode(ALICE, 'DEF567', 'ABC234');
    const oldSnap = await assertSucceeds(getDoc(doc(aliceDb, 'pairCodes', 'ABC234')));
    if (oldSnap.exists()) throw new Error('kode lama harus terhapus');
    const userSnap = await assertSucceeds(getDoc(doc(aliceDb, 'users', 'alice')));
    if (userSnap.data().pairCode !== 'DEF567') throw new Error('pairCode harus kode baru');
  });

  await test('pemilik bisa membatalkan kode', async () => {
    await createProfile(ALICE);
    await makeCode(ALICE, 'ABC234');
    const batch = writeBatch(aliceDb);
    batch.delete(doc(aliceDb, 'pairCodes', 'ABC234'));
    batch.update(doc(aliceDb, 'users', 'alice'), { pairCode: null, updatedAt: serverTimestamp() });
    await assertSucceeds(batch.commit());
  });

  await test('kode tidak bisa dipakai sendiri oleh pembuatnya', async () => {
    await createProfile(ALICE);
    await makeCode(ALICE, 'ABC234');
    await assertFails(joinAs(ALICE, 'ABC234'));
  });

  console.log('\n== Pairing (join) ==');

  await test('join dengan kode sah berhasil dan mengaitkan kedua akun', async () => {
    await createProfile(ALICE);
    await createProfile(BOB);
    await makeCode(ALICE, 'ABC234');
    const cid = await joinAs(BOB, 'ABC234');

    const coupleSnap = await assertSucceeds(getDoc(doc(bobDb, 'couples', cid)));
    const couple = coupleSnap.data();
    if (couple.status !== 'active') throw new Error('status harus active');
    if (couple.createdBy !== 'bob') throw new Error('createdBy harus bob');
    if (couple.members.length !== 2 || !couple.members.includes('alice') || !couple.members.includes('bob')) {
      throw new Error('members salah');
    }
    if (couple.names.alice !== 'Ayu' || couple.names.bob !== 'Bima') throw new Error('names salah');
    if (couple.pairCode !== 'ABC234') throw new Error('pairCode salah');

    const aliceSnap = await assertSucceeds(getDoc(doc(aliceDb, 'users', 'alice')));
    const bobSnap = await assertSucceeds(getDoc(doc(bobDb, 'users', 'bob')));
    if (aliceSnap.data().coupleId !== cid) throw new Error('coupleId alice salah');
    if (aliceSnap.data().pairCode !== null) throw new Error('pairCode alice harus null');
    if (bobSnap.data().coupleId !== cid) throw new Error('coupleId bob salah');
    if (bobSnap.data().pairCode !== null) throw new Error('pairCode bob harus null');
    if (bobSnap.data().consentAt === null) throw new Error('consentAt bob harus terisi saat join');

    const usedCode = await assertSucceeds(getDoc(doc(bobDb, 'pairCodes', 'ABC234')));
    if (usedCode.exists()) throw new Error('kode harus terhapus setelah dipakai');

    // Pasangan tidak bisa saling membaca profil mentah.
    await assertFails(getDoc(doc(bobDb, 'users', 'alice')));
  });

  await test('kode yang sudah dipakai tidak bisa dipakai lagi', async () => {
    await createProfile(ALICE);
    await createProfile(BOB);
    await createProfile(CAROL);
    await makeCode(ALICE, 'ABC234');
    await joinAs(BOB, 'ABC234');

    // Kode sudah dihapus oleh transaksi join: lookup Carol tidak menemukannya.
    const used = await assertSucceeds(getDoc(doc(carolDb, 'pairCodes', 'ABC234')));
    if (used.exists()) throw new Error('kode terpakai seharusnya sudah dihapus');

    // Memaksa membuat pasangan (tanpa transaksi aplikasi) dengan kode terpakai ditolak aturan.
    await assertFails(setDoc(doc(carolDb, 'couples', 'cid-carol'), {
      members: ['carol', 'alice'],
      names: { carol: 'Citra', alice: 'Ayu' },
      status: 'active', createdBy: 'carol', pairCode: 'ABC234',
      createdAt: serverTimestamp(), endedBy: null, endedAt: null,
    }));
    await assertFails(updateDoc(doc(carolDb, 'users', 'carol'), {
      coupleId: 'cid-carol', pairCode: null, consentAt: serverTimestamp(), updatedAt: serverTimestamp(),
    }));
    const carolSnap = await assertSucceeds(getDoc(doc(carolDb, 'users', 'carol')));
    if (carolSnap.data().coupleId !== null) throw new Error('coupleId carol harus tetap null');
  });

  await test('tidak bisa membuat pasangan dengan kode yang tidak ada', async () => {
    await createProfile(BOB);
    await assertFails(setDoc(doc(bobDb, 'couples', 'cid-palsu'), {
      members: ['bob', 'alice'],
      names: { bob: 'Bima', alice: 'Ayu' },
      status: 'active', createdBy: 'bob', pairCode: 'ZZZZZZ',
      createdAt: serverTimestamp(), endedBy: null, endedAt: null,
    }));
  });

  await test('tidak bisa membuat pasangan dengan anggota/nama yang tidak cocok', async () => {
    await createProfile(ALICE);
    await createProfile(BOB);
    await createProfile(CAROL);
    await makeCode(ALICE, 'ABC234');

    // Anggota bukan pemilik kode
    await assertFails(setDoc(doc(bobDb, 'couples', 'cid-1'), {
      members: ['bob', 'carol'],
      names: { bob: 'Bima', carol: 'Citra' },
      status: 'active', createdBy: 'bob', pairCode: 'ABC234',
      createdAt: serverTimestamp(), endedBy: null, endedAt: null,
    }));
    // Nama tidak lengkap
    await assertFails(setDoc(doc(bobDb, 'couples', 'cid-2'), {
      members: ['bob', 'alice'],
      names: { bob: 'Bima' },
      status: 'active', createdBy: 'bob', pairCode: 'ABC234',
      createdAt: serverTimestamp(), endedBy: null, endedAt: null,
    }));
    // Tiga anggota
    await assertFails(setDoc(doc(bobDb, 'couples', 'cid-3'), {
      members: ['bob', 'alice', 'carol'],
      names: { bob: 'Bima', alice: 'Ayu', carol: 'Citra' },
      status: 'active', createdBy: 'bob', pairCode: 'ABC234',
      createdAt: serverTimestamp(), endedBy: null, endedAt: null,
    }));
    // Status bukan active
    await assertFails(setDoc(doc(bobDb, 'couples', 'cid-4'), {
      members: ['bob', 'alice'],
      names: { bob: 'Bima', alice: 'Ayu' },
      status: 'ended', createdBy: 'bob', pairCode: 'ABC234',
      createdAt: serverTimestamp(), endedBy: null, endedAt: null,
    }));
  });

  await test('tidak bisa membuat pasangan tanpa mengaitkan akun sendiri', async () => {
    await createProfile(ALICE);
    await createProfile(BOB);
    await makeCode(ALICE, 'ABC234');
    await assertFails(setDoc(doc(bobDb, 'couples', 'cid-yatim'), {
      members: ['bob', 'alice'],
      names: { bob: 'Bima', alice: 'Ayu' },
      status: 'active', createdBy: 'bob', pairCode: 'ABC234',
      createdAt: serverTimestamp(), endedBy: null, endedAt: null,
    }));
  });

  await test('tidak bisa membuat pasangan tanpa mengaitkan akun pemilik kode', async () => {
    await createProfile(ALICE);
    await createProfile(BOB);
    await makeCode(ALICE, 'ABC234');
    const cid = 'cid-sepihak';
    const batch = writeBatch(bobDb);
    batch.set(doc(bobDb, 'couples', cid), {
      members: ['bob', 'alice'],
      names: { bob: 'Bima', alice: 'Ayu' },
      status: 'active', createdBy: 'bob', pairCode: 'ABC234',
      createdAt: serverTimestamp(), endedBy: null, endedAt: null,
    });
    batch.update(doc(bobDb, 'users', 'bob'), {
      coupleId: cid, pairCode: null, consentAt: serverTimestamp(), updatedAt: serverTimestamp(),
    });
    await assertFails(batch.commit());

    // Kode tetap bisa dipakai untuk join yang benar setelahnya.
    await assertSucceeds(joinAs(BOB, 'ABC234'));
  });

  await test('join tanpa persetujuan baru (consentAt lama) ditolak', async () => {
    await createProfile(ALICE);
    await createProfile(BOB);
    await makeCode(ALICE, 'ABC234');
    await makeCode(BOB, 'BOB234'); // bob punya persetujuan lama & kode sendiri
    const cid = doc(collection(bobDb, 'couples')).id;
    await assertFails(runTransaction(bobDb, async (tx) => {
      const codeSnap = await tx.get(doc(bobDb, 'pairCodes', 'ABC234'));
      const partnerUid = codeSnap.data().uid;
      tx.set(doc(bobDb, 'couples', cid), {
        members: ['bob', partnerUid],
        names: { bob: 'Bima', [partnerUid]: 'Ayu' },
        status: 'active', createdBy: 'bob', pairCode: 'ABC234',
        createdAt: serverTimestamp(), endedBy: null, endedAt: null,
      });
      // consentAt sengaja tidak diperbarui (pakai yang lama)
      tx.update(doc(bobDb, 'users', 'bob'), { coupleId: cid, pairCode: null, updatedAt: serverTimestamp() });
      tx.update(doc(bobDb, 'users', partnerUid), { coupleId: cid, pairCode: null, updatedAt: serverTimestamp() });
    }));
  });

  await test('pihak ketiga tidak bisa mengaitkan akun orang lain ke pasangan', async () => {
    await createProfile(ALICE);
    await createProfile(BOB);
    await createProfile(CAROL);
    await assertFails(updateDoc(doc(bobDb, 'users', 'alice'), {
      coupleId: 'cid-apa-saja', pairCode: null, updatedAt: serverTimestamp(),
    }));
    await assertFails(updateDoc(doc(bobDb, 'users', 'alice'), {
      coupleId: 'cid-apa-saja', pairCode: null, updatedAt: serverTimestamp(),
    }));
  });

  await test('pengguna yang sudah berpasangan tidak bisa join lagi', async () => {
    await pairAliceBob();
    await createProfile(CAROL);
    await makeCode(CAROL, 'CAR234');
    await assertFails(joinAs(BOB, 'CAR234'));
    // Kode carol tetap ada karena transaksi gagal.
    const codeSnap = await assertSucceeds(getDoc(doc(carolDb, 'pairCodes', 'CAR234')));
    if (!codeSnap.exists()) throw new Error('kode carol seharusnya belum terhapus');
  });

  await test('pemilik kode yang sudah berpasangan tidak bisa dikaitkan lagi', async () => {
    await pairAliceBob();
    await createProfile(CAROL);
    await makeCode(CAROL, 'CAR234');
    // Bob (sudah berpasangan dengan alice) mencoba join ke kode carol
    await assertFails(joinAs(BOB, 'CAR234'));
    // Carol mencoba join memakai kode milik alice? alice tak punya kode lagi.
    await assertFails(updateDoc(doc(aliceDb, 'users', 'alice'), {
      pairCode: 'CAR234', updatedAt: serverTimestamp(),
    }));
  });

  await test('kode kedaluwarsa (> 30 menit) ditolak; yang masih segar diterima', async () => {
    // Seed kondisi lewat akses admin (tanpa aturan)
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      const now = Date.now();
      await setDoc(doc(db, 'users', 'alice'), {
        name: 'Ayu', email: ALICE.email, coupleId: null, sharing: false,
        consentAt: Timestamp.fromMillis(now - 60 * 60 * 1000), pairCode: 'OLD234',
        createdAt: Timestamp.fromMillis(now - 60 * 60 * 1000), updatedAt: Timestamp.fromMillis(now),
      });
      await setDoc(doc(db, 'pairCodes', 'OLD234'), {
        uid: 'alice', name: 'Ayu', createdAt: Timestamp.fromMillis(now - 31 * 60 * 1000),
      });
    });
    await createProfile(BOB);
    await assertFails(joinAs(BOB, 'OLD234'));

    // Segarkan createdAt (29 menit lalu) -> boleh
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await setDoc(doc(db, 'pairCodes', 'OLD234'), {
        uid: 'alice', name: 'Ayu', createdAt: Timestamp.fromMillis(Date.now() - 29 * 60 * 1000),
      });
    });
    await assertSucceeds(joinAs(BOB, 'OLD234'));
  });

  console.log('\n== Lokasi terbaru ==');

  await test('pemilik bisa menulis lokasinya, pasangan bisa membaca', async () => {
    const cid = await pairAliceBob();
    const locPath = (uid) => doc(aliceDb, 'couples', cid, 'locations', uid);

    // 1) setSharing (merge)
    await assertSucceeds(setDoc(locPath('alice'), {
      uid: 'alice', name: 'Ayu', sharing: true, sharingChangedAt: serverTimestamp(),
    }, { merge: true }));
    // 2) writeLatest (merge)
    await assertSucceeds(setDoc(locPath('alice'), {
      uid: 'alice', name: 'Ayu', sharing: true, lat: -6.2088, lng: 106.8456,
      accuracy: 12.5, updatedAt: serverTimestamp(),
    }, { merge: true }));

    const bobRead = await assertSucceeds(getDocs(collection(bobDb, 'couples', cid, 'locations')));
    if (bobRead.size !== 1) throw new Error('bob harus melihat 1 dokumen lokasi');
    const data = bobRead.docs[0].data();
    if (data.sharing !== true || data.lat !== -6.2088 || data.name !== 'Ayu') throw new Error('isi lokasi salah');

    // Pemilik juga bisa membaca daftar
    await assertSucceeds(getDocs(collection(aliceDb, 'couples', cid, 'locations')));
  });

  await test('bukan anggota dan tanpa login tidak bisa membaca lokasi', async () => {
    const cid = await pairAliceBob();
    await createProfile(CAROL);
    await assertFails(getDocs(collection(carolDb, 'couples', cid, 'locations')));
    await assertFails(getDoc(doc(carolDb, 'couples', cid, 'locations', 'alice')));
    await assertFails(getDoc(doc(anonDb, 'couples', cid, 'locations', 'alice')));
    await assertFails(getDoc(doc(carolDb, 'couples', cid)));
    // Bob anggota, boleh membaca dokumen pasangan
    await assertSucceeds(getDoc(doc(bobDb, 'couples', cid)));
  });

  await test('tidak bisa menulis lokasi milik orang lain', async () => {
    const cid = await pairAliceBob();
    await assertFails(setDoc(doc(bobDb, 'couples', cid, 'locations', 'alice'), {
      uid: 'alice', name: 'Ayu', sharing: false, sharingChangedAt: serverTimestamp(),
    }, { merge: true }));
    await assertFails(setDoc(doc(bobDb, 'couples', cid, 'locations', 'bob'), {
      uid: 'alice', name: 'Ayu', sharing: false, sharingChangedAt: serverTimestamp(),
    }, { merge: true }));
  });

  await test('validasi isi lokasi: koordinat, uid, field asing', async () => {
    const cid = await pairAliceBob();
    // latitude di luar jangkauan
    await assertFails(setDoc(doc(aliceDb, 'couples', cid, 'locations', 'alice'), {
      uid: 'alice', name: 'Ayu', sharing: true, lat: 999, lng: 106.8, updatedAt: serverTimestamp(),
    }, { merge: true }));
    // longitude di luar jangkauan
    await assertFails(setDoc(doc(aliceDb, 'couples', cid, 'locations', 'alice'), {
      uid: 'alice', name: 'Ayu', sharing: true, lat: -6.2, lng: -999, updatedAt: serverTimestamp(),
    }, { merge: true }));
    // field asing
    await assertFails(setDoc(doc(aliceDb, 'couples', cid, 'locations', 'alice'), {
      uid: 'alice', name: 'Ayu', sharing: true, isAdmin: true, updatedAt: serverTimestamp(),
    }, { merge: true }));
    // sharing bukan boolean
    await assertFails(setDoc(doc(aliceDb, 'couples', cid, 'locations', 'alice'), {
      uid: 'alice', name: 'Ayu', sharing: 'ya', updatedAt: serverTimestamp(),
    }, { merge: true }));
  });

  await test('status jeda terlihat oleh pasangan dan tidak bisa diubah pasangan', async () => {
    const cid = await pairAliceBob();
    // Alice berbagi lalu menjeda
    await assertSucceeds(updateDoc(doc(aliceDb, 'users', 'alice'), { sharing: true, updatedAt: serverTimestamp() }));
    await assertSucceeds(setDoc(doc(aliceDb, 'couples', cid, 'locations', 'alice'), {
      uid: 'alice', name: 'Ayu', sharing: true, sharingChangedAt: serverTimestamp(),
    }, { merge: true }));
    await assertSucceeds(updateDoc(doc(aliceDb, 'users', 'alice'), { sharing: false, updatedAt: serverTimestamp() }));
    await assertSucceeds(setDoc(doc(aliceDb, 'couples', cid, 'locations', 'alice'), {
      uid: 'alice', name: 'Ayu', sharing: false, sharingChangedAt: serverTimestamp(),
    }, { merge: true }));

    const snap = await assertSucceeds(getDoc(doc(bobDb, 'couples', cid, 'locations', 'alice')));
    if (snap.data().sharing !== false) throw new Error('bob harus melihat sharing=false');

    // Bob tidak bisa menyalakan kembali berbagi milik Alice
    await assertFails(setDoc(doc(bobDb, 'couples', cid, 'locations', 'alice'), {
      uid: 'alice', name: 'Ayu', sharing: true, sharingChangedAt: serverTimestamp(),
    }, { merge: true }));
    // Alice menyalakan lagi: boleh
    await assertSucceeds(setDoc(doc(aliceDb, 'couples', cid, 'locations', 'alice'), {
      uid: 'alice', name: 'Ayu', sharing: true, sharingChangedAt: serverTimestamp(),
    }, { merge: true }));
  });

  console.log('\n== Riwayat perjalanan ==');

  await test('pemilik bisa menambah titik riwayat; pasangan bisa membaca', async () => {
    const cid = await pairAliceBob();
    const hist = collection(aliceDb, 'couples', cid, 'history', 'alice', 'points');
    const ref = await assertSucceeds(addDoc(hist, {
      uid: 'alice', lat: -6.2088, lng: 106.8456, accuracy: 12.5, ts: serverTimestamp(),
    }));
    await assertSucceeds(addDoc(hist, {
      uid: 'alice', lat: -6.21, lng: 106.85, accuracy: null, ts: serverTimestamp(),
    }));

    const q = query(collection(bobDb, 'couples', cid, 'history', 'alice', 'points'), orderBy('ts', 'desc'), limit(200));
    const snap = await assertSucceeds(getDocs(q));
    if (snap.size !== 2) throw new Error(`bob harus melihat 2 titik, dapat ${snap.size}`);

    // Pemilik membaca riwayatnya sendiri
    const mine = await assertSucceeds(getDocs(collection(aliceDb, 'couples', cid, 'history', 'alice', 'points')));
    if (mine.size !== 2) throw new Error('alice harus melihat 2 titik');

    // Titik tidak bisa diubah/dihapus
    await assertFails(updateDoc(ref, { lat: 0 }));
    await assertFails(deleteDoc(ref));
  });

  await test('validasi titik riwayat: ts, uid, koordinat, field asing', async () => {
    const cid = await pairAliceBob();
    const hist = collection(aliceDb, 'couples', cid, 'history', 'alice', 'points');
    // ts waktu klien
    await assertFails(addDoc(hist, { uid: 'alice', lat: -6.2, lng: 106.8, accuracy: 5, ts: Timestamp.now() }));
    // uid orang lain
    await assertFails(addDoc(hist, { uid: 'bob', lat: -6.2, lng: 106.8, accuracy: 5, ts: serverTimestamp() }));
    // lat di luar jangkauan
    await assertFails(addDoc(hist, { uid: 'alice', lat: -999, lng: 106.8, accuracy: 5, ts: serverTimestamp() }));
    // field asing
    await assertFails(addDoc(hist, { uid: 'alice', lat: -6.2, lng: 106.8, accuracy: 5, ts: serverTimestamp(), note: 'x' }));
    // menulis ke riwayat orang lain
    await assertFails(addDoc(collection(bobDb, 'couples', cid, 'history', 'alice', 'points'), {
      uid: 'alice', lat: -6.2, lng: 106.8, accuracy: 5, ts: serverTimestamp(),
    }));
  });

  await test('bukan anggota tidak bisa membaca riwayat', async () => {
    const cid = await pairAliceBob();
    await createProfile(CAROL);
    await assertFails(getDocs(collection(carolDb, 'couples', cid, 'history', 'alice', 'points')));
    await assertFails(getDocs(collection(anonDb, 'couples', cid, 'history', 'alice', 'points')));
  });

  console.log('\n== Mengakhiri pasangan ==');

  async function endAs(user, cid) {
    const db = dbOf(user);
    await runTransaction(db, async (tx) => {
      tx.update(doc(db, 'couples', cid), { status: 'ended', endedBy: user.uid, endedAt: serverTimestamp() });
      tx.update(doc(db, 'users', user.uid), { coupleId: null, sharing: false, pairCode: null, updatedAt: serverTimestamp() });
    });
  }

  async function seedAliceData(cid) {
    await assertSucceeds(setDoc(doc(aliceDb, 'couples', cid, 'locations', 'alice'), {
      uid: 'alice', name: 'Ayu', sharing: true, lat: -6.2, lng: 106.8, accuracy: 10, sharingChangedAt: serverTimestamp(), updatedAt: serverTimestamp(),
    }, { merge: true }));
    await assertSucceeds(addDoc(collection(aliceDb, 'couples', cid, 'history', 'alice', 'points'), {
      uid: 'alice', lat: -6.2, lng: 106.8, accuracy: 10, ts: serverTimestamp(),
    }));
  }

  await test('anggota bisa mengakhiri pasangan; kedua akun terlepas', async () => {
    const cid = await pairAliceBob();
    await assertSucceeds(updateDoc(doc(aliceDb, 'users', 'alice'), { sharing: true, updatedAt: serverTimestamp() }));
    await seedAliceData(cid);

    await endAs(BOB, cid);

    const coupleSnap = await assertSucceeds(getDoc(doc(aliceDb, 'couples', cid)));
    if (coupleSnap.data().status !== 'ended') throw new Error('status harus ended');
    if (coupleSnap.data().endedBy !== 'bob') throw new Error('endedBy harus bob');
    if (!coupleSnap.data().endedAt) throw new Error('endedAt harus terisi');
    const bobSnap = await assertSucceeds(getDoc(doc(bobDb, 'users', 'bob')));
    if (bobSnap.data().coupleId !== null || bobSnap.data().sharing !== false) throw new Error('akun bob harus terlepas');
  });

  await test('setelah diakhiri: data lokasi & riwayat tidak bisa dibaca/ditulis', async () => {
    const cid = await pairAliceBob();
    await seedAliceData(cid);
    await endAs(BOB, cid);

    // Alice masih bisa melihat dokumen pasangan (untuk tahu status ended)
    await assertSucceeds(getDoc(doc(aliceDb, 'couples', cid)));
    // Tetapi tidak bisa membaca/menulis lokasi/riwayat
    await assertFails(getDoc(doc(aliceDb, 'couples', cid, 'locations', 'alice')));
    await assertFails(getDocs(collection(aliceDb, 'couples', cid, 'locations')));
    await assertFails(getDocs(collection(aliceDb, 'couples', cid, 'history', 'alice', 'points')));
    await assertFails(setDoc(doc(aliceDb, 'couples', cid, 'locations', 'alice'), {
      uid: 'alice', name: 'Ayu', sharing: false, sharingChangedAt: serverTimestamp(),
    }, { merge: true }));
    await assertFails(addDoc(collection(aliceDb, 'couples', cid, 'history', 'alice', 'points'), {
      uid: 'alice', lat: -6.2, lng: 106.8, accuracy: 5, ts: serverTimestamp(),
    }));
    // Alice bisa membersihkan profilnya sendiri (clearMyCouple)
    await assertSucceeds(updateDoc(doc(aliceDb, 'users', 'alice'), {
      coupleId: null, sharing: false, pairCode: null, updatedAt: serverTimestamp(),
    }));
    // Alice tidak bisa membersihkan profil Bob
    await assertFails(updateDoc(doc(aliceDb, 'users', 'bob'), {
      coupleId: null, sharing: false, pairCode: null, updatedAt: serverTimestamp(),
    }));
  });

  await test('pasangan yang sudah diakhiri tidak bisa dihidupkan lagi / diubah sembarang', async () => {
    const cid = await pairAliceBob();
    await endAs(BOB, cid);

    // Hidupkan lagi
    await assertFails(updateDoc(doc(aliceDb, 'couples', cid), {
      status: 'active', endedBy: null, endedAt: null,
    }));
    // Tambah field / ubah anggota
    await assertFails(updateDoc(doc(aliceDb, 'couples', cid), { members: ['alice', 'carol'] }));
    // Hapus dokumen
    await assertFails(deleteDoc(doc(aliceDb, 'couples', cid)));
    // Sudah ended, update lagi ditolak
    await assertFails(updateDoc(doc(aliceDb, 'couples', cid), { endedBy: 'alice', endedAt: serverTimestamp() }));
  });

  await test('endedBy harus diri sendiri, dan bukan anggota tidak bisa mengakhiri', async () => {
    const cid = await pairAliceBob();
    // Bob mencoba mengatasnamakan Alice untuk endedBy (sekaligus melepas dirinya)
    await assertFails(updateDoc(doc(bobDb, 'couples', cid), {
      status: 'ended', endedBy: 'alice', endedAt: serverTimestamp(),
    }));
    // Tanpa endedAt
    await assertFails(updateDoc(doc(bobDb, 'couples', cid), { status: 'ended', endedBy: 'bob' }));
    // Carol bukan anggota
    await createProfile(CAROL);
    await assertFails(updateDoc(doc(carolDb, 'couples', cid), {
      status: 'ended', endedBy: 'carol', endedAt: serverTimestamp(),
    }));
    // Bob dengan field benar: boleh
    await assertSucceeds(updateDoc(doc(bobDb, 'couples', cid), {
      status: 'ended', endedBy: 'bob', endedAt: serverTimestamp(),
    }));
  });

  console.log(`\nSelesai: ${passed} lulus, ${failures.length} gagal.`);
  await testEnv.cleanup();
  if (failures.length > 0) {
    console.log('\nDaftar gagal:');
    for (const f of failures) console.log(' - ' + f.name);
    process.exitCode = 1;
  }
}

main().catch((err) => {
  console.error('Fatal:', err);
  process.exitCode = 1;
});
