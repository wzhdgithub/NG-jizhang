import assert from 'node:assert/strict';
import { generateKeyPairSync } from 'node:crypto';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';

import { createManifest, hashFile, parseApk, verifyManifest } from '../tool/release_manifest.mjs';

const badging = "package: name='dev.localfinance.accounting' versionCode='2' versionName='0.2.0'\nsdkVersion:'24'\n";

test('release metadata matches the signed APK and rejects rollback, tampering and incorrect credentials', async () => {
  const directory = mkdtempSync(join(tmpdir(), 'synthetic-android-release-'));
  try {
    const pair = generateKeyPairSync('ed25519');
    const env = {
      UPDATE_PUBLIC_KEY: Buffer.from(pair.publicKey.export({ format: 'jwk' }).x, 'base64url').toString('base64'),
      UPDATE_PRIVATE_KEY: pair.privateKey.export({ format: 'pem', type: 'pkcs8' }),
    };
    const args = { directory, tag: 'v0.2.0', repository: 'wzhdgithub/NG-jizhang',
      publishedAt: '2026-12-04T00:00:00Z', env };
    const fixture = (name, contents) => writeFileSync(join(directory, name), contents);
    fixture('ng-jizhang.apk', 'synthetic APK bytes');
    fixture('badging.txt', badging);
    fixture('notes.md', 'Synthetic release notes');
    const envelope = await createManifest(args);
    const manifest = verifyManifest(envelope, env.UPDATE_PUBLIC_KEY);
    assert.equal(manifest.versionCode, 2);
    assert.equal(manifest.apkBytes, 19);
    assert.equal(manifest.sha256, await hashFile(join(directory, 'ng-jizhang.apk')));
    assert.equal(manifest.forceUpdate, false);
    assert.deepEqual(manifest.fallbackApkUrls, []);
    assert.equal(await createManifest({ ...args, previous: envelope }), envelope);
    assert.throws(() => verifyManifest(JSON.stringify({ ...JSON.parse(envelope), payload: 'YWx0ZXJlZA==' }),
      env.UPDATE_PUBLIC_KEY), /invalid signature/);
    assert.throws(() => parseApk(badging + 'application-debuggable\n', args.tag), /does not match/);
    assert.throws(() => parseApk(badging, 'v0.1.0'), /does not match/);
    assert.throws(() => parseApk(badging, 'v0.02.0'), /Invalid release tag/);
    const other = generateKeyPairSync('ed25519').privateKey.export({ format: 'pem', type: 'pkcs8' });
    await assert.rejects(createManifest({ ...args, env: { ...env, UPDATE_PRIVATE_KEY: other } }), /do not match/);
    await assert.rejects(createManifest({ ...args, env: { ...env, APK_FALLBACK_URLS: '["http://localhost/apk"]' } }),
      /HTTPS/);
    fixture('ng-jizhang.apk', 'changed APK bytes');
    await assert.rejects(createManifest({ ...args, previous: envelope }), /must increase/);
  } finally {
    rmSync(directory, { recursive: true });
  }
});
