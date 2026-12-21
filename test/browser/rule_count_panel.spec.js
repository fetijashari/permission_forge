#!/usr/bin/env node
// The rule builder's count panel in a real browser (pf_admin.js).
// test/support/preview_app.rb --rule-count prints a PREVIEW line whose
// rule_count.edit is the edit form of the rule `name equal 'Acme'`, counted
// under an admin who reads every Customer (Acme, Acme, Globex). This drives
// the panel under the system Chrome (playwright-core, channel: 'chrome',
// nothing downloaded) and fails when:
//   - pressing Count records does not say "2 of 3 records you can read";
//   - a changed value leaves a number in the panel (it was the rule's before);
//   - a count in flight shows the number of the count before it;
//   - a count that fails (an error, a redirect, no answer, an answer that is
//     not the count fragment) leaves a number in the panel, or does not say
//     it failed, in the words the panel carries;
//   - the answer to a count asked before the value changed fills the panel.
//
//   node test/browser/rule_count_panel.spec.js --log tmp/browser/rule-count.log [--shots tmp/browser]
//
// Exit status 1 on any failure, with a screenshot per failing flow under
// --shots. The request-level tests of the count are
// test/permission_forge/html/rule_match_count_test.rb; this is where the
// script is seen.
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright-core');

const args = Object.fromEntries(process.argv.slice(2).map((arg, index, all) => (arg.startsWith('--') ? [arg.slice(2), all[index + 1]] : null)).filter(Boolean));
const shots = args.shots || null;
const NUMBER = /\d+ of \d+/;

// The PREVIEW line of the preview app's log, once it is there.
const readPreview = async (file) => {
  const deadline = Date.now() + 180000;
  while (Date.now() < deadline) {
    if (fs.existsSync(file)) {
      const line = fs.readFileSync(file, 'utf8').split('\n').find((l) => l.startsWith('PREVIEW:'));
      if (line) return JSON.parse(line.slice('PREVIEW:'.length));
    }
    await new Promise((resolve) => setTimeout(resolve, 500));
  }
  throw new Error(`no PREVIEW line in ${file} after 180s`);
};

const assert = (condition, message) => {
  if (!condition) throw new Error(message);
};

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

const panel = (page) => page.locator('[data-pf-rule-count]');
const text = async (page) => (await panel(page).innerText()).replace(/\s+/g, ' ').trim();
const value = (page) => page.locator('input[name="rule[value]"]');
const press = (page) => page.click('button[data-pf-rule-count-button]');

// What the panel shows: the server's status (counted, unavailable, ...),
// the script's own state (pending, failed), or empty.
const shown = (page) => panel(page).evaluate((box) => {
  const status = box.querySelector('[data-pf-rule-count-status]');
  if (status) return status.getAttribute('data-pf-rule-count-status');
  const state = box.querySelector('[data-pf-rule-count-state]');
  if (state) return state.getAttribute('data-pf-rule-count-state');
  return box.textContent.trim() === '' ? 'empty' : `other: ${box.textContent.trim()}`;
});

const until = async (page, wanted, what) => {
  const deadline = Date.now() + 10000;
  let last = null;
  while (Date.now() < deadline) {
    last = await shown(page);
    if (last === wanted) return;
    await sleep(50);
  }
  throw new Error(`${what}: the panel shows ${last}, not ${wanted} ("${await text(page)}")`);
};

// The count of the rule as loaded: 2 of 3.
const counted = async (page) => {
  await press(page);
  await until(page, 'counted', 'Count records pressed');
  assert((await text(page)).includes('2 of 3 records you can read'), `the count says 2 of 3 (got "${await text(page)}")`);
};

// Every count request is answered by `answer` from now on.
const answerCounts = (page, answer) => page.route((url) => url.pathname.endsWith('/rules/count'), answer);

const flows = {
  // The count as loaded, and again after the value changed.
  async counts(page) {
    assert((await shown(page)) === 'empty', 'the panel is empty before a count');
    await counted(page);
    await value(page).fill('Globex');
    await press(page);
    await until(page, 'counted', 'Count records pressed after the value changed');
    assert((await text(page)).includes('1 of 3 records you can read'), `the count of Globex says 1 of 3 (got "${await text(page)}")`);
  },

  // A changed value empties the panel at once: the number was the rule's before.
  async valueChangeClears(page) {
    await counted(page);
    await value(page).fill('nobody');
    const now = await text(page);
    assert(!NUMBER.test(now), `after the value changed the panel still says "${now}"`);
    await sleep(600); // the preview is fetched again meanwhile
    assert((await shown(page)) === 'empty', `the panel stays empty (shows ${await shown(page)}: "${await text(page)}")`);
  },

  // While a count runs, the number of the count before is not shown.
  async inFlight(page) {
    await counted(page);
    let release;
    const held = new Promise((resolve) => { release = resolve; });
    await answerCounts(page, async (route) => { await held; await route.continue().catch(() => {}); });
    await press(page);
    await sleep(300);
    const during = await text(page);
    assert(!NUMBER.test(during), `while the count runs the panel says "${during}"`);
    assert((await shown(page)) === 'pending', `while the count runs the panel shows ${await shown(page)}, not pending`);
    const pending = await panel(page).getAttribute('data-pf-rule-count-pending');
    assert(pending && during.includes(pending), `the pending text is the panel's own ("${pending}" in "${during}")`);
    release();
    await until(page, 'counted', 'the count that ran');
  },

  // A count that fails says so, and shows no number.
  async failures(page, preview) {
    const kinds = {
      'a server error': (route) => route.fulfill({ status: 500, contentType: 'text/html', body: '<html><body>Something went wrong</body></html>' }),
      'a redirect': (route) => route.fulfill({ status: 302, headers: { location: `${preview.base}${preview.rule_count.edit}` } }),
      'no answer': (route) => route.abort('failed'),
      'an answer that is not the count': (route) => route.fulfill({ status: 200, contentType: 'text/html', body: '<p>Please sign in</p>' })
    };
    const failed = await panel(page).getAttribute('data-pf-rule-count-failed');
    assert(failed, 'the panel carries the failed text');
    for (const [kind, answer] of Object.entries(kinds)) {
      await counted(page);
      await answerCounts(page, answer);
      await press(page);
      await until(page, 'failed', `a count answered with ${kind}`);
      const now = await text(page);
      assert(!NUMBER.test(now), `after ${kind} the panel says "${now}"`);
      assert(now.includes(failed), `after ${kind} the panel says the failed text ("${now}")`);
      await page.unrouteAll({ behavior: 'ignoreErrors' });
    }
  },

  // The answer to a count asked before the value changed never fills the panel.
  async staleAnswer(page) {
    let release;
    const held = new Promise((resolve) => { release = resolve; });
    await answerCounts(page, async (route) => { await held; await route.continue().catch(() => {}); });
    await press(page);
    await sleep(200);
    await value(page).fill('Globex');
    release();
    await sleep(1500);
    const now = await text(page);
    assert(!NUMBER.test(now), `the count asked for Acme filled the panel after the value became Globex: "${now}"`);
    await page.unrouteAll({ behavior: 'ignoreErrors' });
    await press(page);
    await until(page, 'counted', 'Count records pressed for Globex');
    assert((await text(page)).includes('1 of 3 records you can read'), `the count of Globex says 1 of 3 (got "${await text(page)}")`);
  }
};

(async () => {
  const preview = await readPreview(args.log);
  assert(preview.rule_count && preview.rule_count.edit, 'the preview app runs with --rule-count');
  const browser = await chromium.launch({ channel: 'chrome', headless: true });
  const failures = [];
  for (const [name, flow] of Object.entries(flows)) {
    const context = await browser.newContext({ viewport: { width: 1024, height: 768 } });
    const page = await context.newPage();
    try {
      await page.goto(`${preview.base}${preview.rule_count.edit}`);
      await page.locator('button[data-pf-rule-count-button]').waitFor({ timeout: 10000 });
      await flow(page, preview);
      console.log(`ok   ${name}`);
    } catch (error) {
      failures.push(`${name}: ${error.message} (at ${page.url()})`);
      console.log(`FAIL ${name}: ${error.message}`);
      if (shots) {
        fs.mkdirSync(shots, { recursive: true });
        await page.screenshot({ path: path.join(shots, `rule-count-${name}.png`), fullPage: true }).catch(() => {});
      }
    }
    await context.close();
  }
  await browser.close();
  if (failures.length) {
    console.error(`\n${failures.length} flow(s) failed:\n  ${failures.join('\n  ')}`);
    process.exit(1);
  }
})().catch((error) => {
  console.error(error);
  process.exit(1);
});
