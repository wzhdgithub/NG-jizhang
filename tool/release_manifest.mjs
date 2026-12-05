import { createHash, createPrivateKey, createPublicKey, sign, verify } from 'node:crypto';
import { createReadStream, readFileSync, statSync, writeFileSync } from 'node:fs';

const expectedPackage = 'dev.localfinance.accounting';
const fail = (message) => { throw new Error(message); };

function keyBytes(publicKey) {
  if (!/^[A-Za-z0-9+/]{43}=$/.test(publicKey ?? '')) fail('Invalid Ed25519 public key');
  return Buffer.from(publicKey, 'base64');
}

function publicKeyObject(publicKey) {
  const key = keyBytes(publicKey);
  return createPublicKey({
    format: 'jwk', key: { kty: 'OKP', crv: 'Ed25519', x: key.toString('base64url') },
  });
}

function validateUrl(value) {
  const url = new URL(value);
  if (url.protocol !== 'https:' || url.username || url.password || url.hash) fail('Expected HTTPS URL');
  return url.toString();
}

export function parseApk(badging, tag) {
  if (!/^v(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$/.test(tag)) fail('Invalid release tag');
  const metadata = /^package: name='([^']+)' versionCode='(\d+)' versionName='([^']+)'/m.exec(badging);
  const api = Number(/^sdkVersion:'(\d+)'/m.exec(badging)?.[1]);
  const code = Number(metadata?.[2]);
  if (metadata?.[1] !== expectedPackage || metadata?.[3] !== tag.slice(1) ||
      !Number.isInteger(code) || code < 1 || code > 2100000000 ||
      !Number.isInteger(api) || api < 24 || api > 1000 ||
      /^application-debuggable/m.test(badging)) fail('APK metadata does not match the release');
  return { packageName: expectedPackage, versionName: metadata[3], versionCode: code, minimumAndroidApi: api };
}

export function verifyManifest(envelope, publicKey) {
  const { payload, signature } = JSON.parse(envelope);
  const bytes = Buffer.from(payload, 'base64');
  if (!verify(null, bytes, publicKeyObject(publicKey), Buffer.from(signature, 'base64'))) {
    fail('Existing update manifest has an invalid signature');
  }
  const manifest = JSON.parse(bytes.toString('utf8'));
  if (manifest.schemaVersion !== 1 || manifest.channel !== 'stable' ||
      manifest.packageName !== expectedPackage || !Number.isInteger(manifest.versionCode)) {
    fail('Existing update manifest has invalid metadata');
  }
  return manifest;
}

export async function hashFile(path) {
  const hash = createHash('sha256');
  for await (const chunk of createReadStream(path)) hash.update(chunk);
  return hash.digest('hex');
}

const releaseAbis = ['arm64-v8a', 'armeabi-v7a', 'x86_64'];

async function readArtifact(directory, releaseUrl, name, fallbackApkUrls = []) {
  const file = directory + '/' + name;
  const apkBytes = statSync(file).size;
  if (apkBytes < 1 || apkBytes > 512 * 1024 * 1024) fail('Invalid APK size');
  return {
    apkUrl: validateUrl(releaseUrl + '/' + name),
    fallbackApkUrls: fallbackApkUrls.map(validateUrl),
    apkBytes,
    sha256: await hashFile(file),
  };
}

function sameVariants(before, after) {
  return Object.keys(before).length === Object.keys(after).length &&
    Object.entries(after).every(([abi, target]) => before[abi]?.sha256 === target.sha256);
}

export async function createManifest({ directory, tag, repository, publishedAt, previous, env }) {
  const releaseUrl = 'https://github.com/' + repository + '/releases/download/' + tag;
  const meta = parseApk(readFileSync(directory + '/badging.txt', 'utf8'), tag);
  const notes = readFileSync(directory + '/notes.md', 'utf8').trim();
  const date = new Date(publishedAt);
  if (!Number.isFinite(date.valueOf()) || !notes || notes.length > 16000) {
    fail('Invalid release notes or date');
  }
  const minimum = Number(env.MINIMUM_SUPPORTED_VERSION_CODE || '1');
  const force = env.FORCE_UPDATE || 'false';
  if (!Number.isInteger(minimum) || minimum < 1 || minimum > meta.versionCode ||
      !['true', 'false'].includes(force)) fail('Invalid update policy');
  const fallback = JSON.parse(env.APK_FALLBACK_URLS || '[]');
  if (!Array.isArray(fallback) || fallback.length > 3) fail('Expected at most three fallback URLs');
  for (const source of [env.ACCOUNTING_UPDATE_PRIMARY, env.ACCOUNTING_UPDATE_FALLBACK]) {
    if (source) validateUrl(source);
  }

  const universal = await readArtifact(directory, releaseUrl, 'ng-jizhang.apk', fallback);
  const apkVariants = {};
  const mirror = env.VERIFIED_GITEE_RELEASE_URL;
  if (mirror) {
    const address = new URL(validateUrl(mirror));
    if (address.hostname !== 'gitee.com' ||
        !address.pathname.endsWith('/releases/download/' + tag) || address.search || address.port) {
      fail('Invalid verified Gitee release address');
    }
  }
  for (const abi of releaseAbis) {
    const badging = readFileSync(directory + '/badging-' + abi + '.txt', 'utf8');
    const variant = parseApk(badging, tag);
    if (variant.versionCode !== meta.versionCode || variant.minimumAndroidApi !== meta.minimumAndroidApi ||
        /^native-code: *(.*)$/m.exec(badging)?.[1].trim() !== "'" + abi + "'") {
      fail('APK metadata does not match release ABI: ' + abi);
    }
    const name = 'ng-jizhang-' + abi + '.apk';
    const variantAsset = await readArtifact(directory, releaseUrl, name);
    if (env.GITEE_OWNER && variantAsset.apkBytes > 100_000_000) {
      fail('Split APK exceeds Gitee attachment limit: ' + abi);
    }
    apkVariants[abi] = mirror ? {
      ...variantAsset,
      apkUrl: validateUrl(mirror + '/' + name),
      fallbackApkUrls: [variantAsset.apkUrl],
    } : variantAsset;
  }
  if (previous) {
    const old = verifyManifest(previous, env.UPDATE_PUBLIC_KEY);
    for (const [abi, item] of Object.entries({ universal, ...apkVariants })) {
      const last = abi === 'universal' ? old.apkBytes : old.apkVariants?.[abi]?.apkBytes;
      if (Number.isInteger(last) && item.apkBytes - last > Math.max(2 * 1024 * 1024, last * 0.03)) {
        fail('Release APK exceeds regression budget: ' + abi);
      }
    }
    if (old.versionCode > meta.versionCode ||
        (old.versionCode === meta.versionCode && (old.sha256 !== universal.sha256 ||
          old.versionName !== meta.versionName || !sameVariants(old.apkVariants ?? {}, apkVariants)))) {
      fail('Release versionCode must increase for a different APK');
    }
  }

  const manifest = {
    schemaVersion: 1, channel: 'stable', ...meta,
    publishedAt: date.toISOString(), releaseNotes: notes,
    ...universal, apkVariants, minimumSupportedVersionCode: minimum, forceUpdate: force === 'true',
  };
  const key = createPrivateKey(env.UPDATE_PRIVATE_KEY);
  const publicKey = createPublicKey(key).export({ format: 'jwk' });
  if (key.asymmetricKeyType !== 'ed25519' ||
      publicKey.x !== keyBytes(env.UPDATE_PUBLIC_KEY).toString('base64url')) fail('Update keys do not match');
  const payload = Buffer.from(JSON.stringify(manifest), 'utf8');
  const envelope = JSON.stringify({
    payload: payload.toString('base64'),
    signature: sign(null, payload, key).toString('base64'),
  }) + '\n';
  verifyManifest(envelope, env.UPDATE_PUBLIC_KEY);
  return envelope;
}

if (process.argv[2] === 'create') {
  const [, , , directory, tag, repository, publishedAt, previousFile] = process.argv;
  const previous = previousFile ? readFileSync(previousFile, 'utf8') : undefined;
  const envelope = await createManifest({ directory, tag, repository, publishedAt, previous, env: process.env });
  writeFileSync(directory + '/stable.json', envelope);
}
