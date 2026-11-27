'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const root = path.resolve(__dirname, '..');

test('widget background is a named image set, not just a loose PNG', () => {
  const folder = path.join(root, 'ios/PlannerWidget/Assets.xcassets/GoalBackdrop.imageset');
  const manifest = JSON.parse(fs.readFileSync(path.join(folder, 'Contents.json'), 'utf8'));
  const image = manifest.images.find(item => item.idiom === 'universal' && item.filename);
  assert.ok(image);
  const bytes = fs.readFileSync(path.join(folder, image.filename));
  assert.equal(bytes.subarray(0, 8).toString('hex'), '89504e470d0a1a0a');
});

test('widget target compiles its asset catalog', { skip: process.platform !== 'darwin' }, () => {
  const project = JSON.parse(execFileSync('plutil', ['-convert', 'json', '-o', '-', path.join(root, 'ios/Planner.xcodeproj/project.pbxproj')], { encoding: 'utf8' }));
  const entries = Object.entries(project.objects);
  const [catalogId] = entries.find(([, item]) => item.isa === 'PBXFileReference' && item.path === 'Assets.xcassets');
  const [, target] = entries.find(([, item]) => item.isa === 'PBXNativeTarget' && item.name === 'PlannerWidget');
  const resources = target.buildPhases.map(id => project.objects[id]).find(item => item.isa === 'PBXResourcesBuildPhase');
  assert.ok(resources.files.some(id => project.objects[id].fileRef === catalogId));
});

test('built widget contains the GoalBackdrop rendition', { skip: !process.env.PLANNER_WIDGET_BUNDLE }, () => {
  const catalog = path.join(process.env.PLANNER_WIDGET_BUNDLE, 'Assets.car');
  const assets = JSON.parse(execFileSync('xcrun', ['assetutil', '--info', catalog], { encoding: 'utf8' }));
  assert.ok(assets.some(asset => asset.Name === 'GoalBackdrop' && asset.PixelWidth > 0 && asset.PixelHeight > 0));
});
