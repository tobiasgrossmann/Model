import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import assert from 'node:assert/strict';

function ensureModelDirectoryExists(modelFileURL) {
  const directory = path.dirname(modelFileURL);

  if (fs.existsSync(directory)) {
    const stats = fs.statSync(directory);
    if (stats.isDirectory()) {
      return;
    }
    fs.rmSync(directory, { recursive: true, force: true });
  }

  fs.mkdirSync(directory, { recursive: true });
}

function finalizeDownload({ sourceURL, finalURL, stagedURL }) {
  if (!fs.existsSync(sourceURL)) {
    throw new Error('Source file is missing');
  }

  ensureModelDirectoryExists(finalURL);

  if (fs.existsSync(stagedURL)) {
    fs.rmSync(stagedURL, { force: true });
  }

  fs.renameSync(sourceURL, stagedURL);

  if (fs.existsSync(finalURL)) {
    fs.rmSync(finalURL, { force: true });
  }

  try {
    fs.renameSync(stagedURL, finalURL);
  } catch {
    if (fs.existsSync(finalURL)) {
      fs.rmSync(finalURL, { force: true });
    }
    fs.renameSync(stagedURL, finalURL);
  }

  if (fs.existsSync(stagedURL)) {
    fs.rmSync(stagedURL, { force: true });
  }
}

test('finalizeDownload removes stale file path and replaces the model with a tiny downloaded file', () => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'fitcoach-download-'));
  const modelDir = path.join(root, 'FitCoachApp');
  const finalURL = path.join(modelDir, 'model.gguf');
  const stagedURL = path.join(modelDir, 'model.gguf.staged');
  const sourceURL = path.join(root, 'downloaded-small-model.bin');

  fs.mkdirSync(path.dirname(modelDir), { recursive: true });
  fs.writeFileSync(sourceURL, 'tiny model payload\nsecond line\n');

  // Simulate the bug: the path at modelDir was previously a file instead of a directory.
  fs.writeFileSync(modelDir, 'stale-file');

  assert.equal(fs.existsSync(modelDir), true);
  assert.equal(fs.statSync(modelDir).isDirectory(), false);

  finalizeDownload({ sourceURL, finalURL, stagedURL });

  assert.equal(fs.existsSync(finalURL), true);
  assert.equal(fs.existsSync(stagedURL), false);
  assert.equal(fs.readFileSync(finalURL, 'utf8'), 'tiny model payload\nsecond line\n');

  fs.rmSync(root, { recursive: true, force: true });
});

test('finalizeDownload removes a stale staged file before replacing the active model', () => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'fitcoach-download-'));
  const modelDir = path.join(root, 'FitCoachApp');
  const finalURL = path.join(modelDir, 'model.gguf');
  const stagedURL = path.join(modelDir, 'model.gguf.staged');
  const sourceURL = path.join(root, 'downloaded-small-model.bin');

  fs.mkdirSync(modelDir, { recursive: true });
  fs.writeFileSync(stagedURL, 'stale temp data');
  fs.writeFileSync(sourceURL, 'new tiny model data');

  finalizeDownload({ sourceURL, finalURL, stagedURL });

  assert.equal(fs.existsSync(finalURL), true);
  assert.equal(fs.existsSync(stagedURL), false);
  assert.equal(fs.readFileSync(finalURL, 'utf8'), 'new tiny model data');

  fs.rmSync(root, { recursive: true, force: true });
});
