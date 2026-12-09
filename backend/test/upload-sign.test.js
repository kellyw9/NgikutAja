const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const { createUploadSignHandler, cloudinarySignature } = require('../api/upload-sign');

const firebase = () => ({
  auth: () => ({
    verifyIdToken: async (t) => {
      if (t !== 'tok-budi') throw new Error('token salah');
      return { uid: 'budi' };
    },
  }),
});
const res = () => {
  const r = { code: 200 };
  r.status = (c) => ((r.code = c), r);
  r.json = (b) => ((r.body = b), r);
  r.end = () => r;
  r.setHeader = () => {};
  return r;
};
const env = { CLOUDINARY_CLOUD_NAME: 'demo', CLOUDINARY_API_KEY: '123', CLOUDINARY_API_SECRET: 'rahasia' };

test('tanda tangan Cloudinary: parameter urut abjad, digabung &, ditambah secret, SHA-1', () => {
  const expected = crypto.createHash('sha1').update('folder=ngikutaja/budi&timestamp=1700000000rahasia').digest('hex');
  assert.equal(cloudinarySignature({ timestamp: 1700000000, folder: 'ngikutaja/budi' }, 'rahasia'), expected);
});

test('akun yang login mendapat tanda tangan untuk foldernya sendiri; secret tidak ikut dikirim', async () => {
  const h = createUploadSignHandler({ firebase, env, now: () => 1700000000123 });
  const r = await h({ method: 'POST', headers: { authorization: 'Bearer tok-budi' } }, res());
  assert.equal(r.code, 200);
  assert.deepEqual(Object.keys(r.body).sort(), ['apiKey', 'cloudName', 'folder', 'signature', 'timestamp']);
  assert.equal(r.body.folder, 'ngikutaja/budi');
  assert.equal(r.body.timestamp, 1700000000);
  assert.equal(r.body.signature, cloudinarySignature({ folder: 'ngikutaja/budi', timestamp: 1700000000 }, 'rahasia'));
  assert.ok(!JSON.stringify(r.body).includes('rahasia'));
});

test('tanpa login ditolak; tanpa pengaturan Cloudinary dibalas 501', async () => {
  const h = createUploadSignHandler({ firebase, env });
  assert.equal((await h({ method: 'POST', headers: { authorization: 'Bearer palsu' } }, res())).code, 401);
  const off = createUploadSignHandler({ firebase, env: {} });
  assert.equal((await off({ method: 'POST', headers: { authorization: 'Bearer tok-budi' } }, res())).code, 501);
});
