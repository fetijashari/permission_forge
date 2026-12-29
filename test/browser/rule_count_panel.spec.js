#!/usr/bin/env node
// The rule builder's count panel in a real browser (pf_admin.js).
// test/support/preview_app.rb --rule-count prints a PREVIEW line whose
// rule_count.edit is the edit form of the rule `name equal 'Acme'`, counted
// under an admin who reads every Customer (Acme, Acme, Globex). This drives
// the panel under the system Chrome (playwright-core, channel: 'chrome',
// nothing downloaded) and fails when:
//   - pressing Count records does not say "2 of 3 records you can read";
//   - a changed value or join choice leaves a number in the panel (it was
//     the rule's before);
//   - a count in flight shows the number of the count before it;
//   - a count that fails (an error, a redirect, no answer, an answer that is
//     not the count fragment) leaves a number in the panel, or does not say
//     it failed, in the words the panel carries;
//   - the answer to a count asked before the value changed fills the panel;
//   - on the Rules tab (rule_count.tab), a count of one rule leaves another
//     rule's panel waiting, or the holder picker of a rule that compares the
//     current user does not count for the person chosen, or a press inside
//     a panel drops the keyboard focus out of it.
//
//   node test/browser/rule_count_panel.spec.js --log tmp/browser/rule-count.log [--shots tmp/browser]
//
// Exit status 1 on any failure, with a screenshot per failing flow under
// --shots. The request-level tests of the count are
// test/permission_forge/html/rule_match_count_test.rb; this is where the
// script is seen. Every wait is on something the page shows or a request
// the page makes, never on a fixed time: a flow passes or fails the same way
// on a fast machine and a slow one.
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

const panel = (page) => page.locator('[data-pf-rule-count]');
const text = async (page) => (await panel(page).innerText()).replace(/\s+/g, ' ').trim();
const value = (page) => page.locator('input[name="rule[value]"]');
const press = (page) => page.click('button[data-pf-rule-count-button]');

// What a panel shows: the server's status (counted, unavailable, ...), the
// script's own state (pending, failed), or empty. Runs in the page, as one
// function with its arguments (never a source string): `name` picks the
// panel of the Rules tab's card of that rule, no name the page's first
// panel. With `wanted` it answers whether the panel shows it, for
// page.waitForFunction; without, what the panel shows.
const panelState = ({ name, wanted }) => {
  const box = name == null
    ? document.querySelector('[data-pf-rule-count]')
    : Array.from(document.querySelectorAll('.pf-rule'))
      .filter((c) => (c.querySelector('b') || {}).textContent === name)
      .map((c) => c.querySelector('[data-pf-rule-count]'))[0];
  let state = 'none';
  if (box) {
    const status = box.querySelector('[data-pf-rule-count-status]');
    const own = box.querySelector('[data-pf-rule-count-state]');
    if (status) state = status.getAttribute('data-pf-rule-count-status');
    else if (own) state = own.getAttribute('data-pf-rule-count-state');
    else state = box.textContent.trim() === '' ? 'empty' : `other: ${box.textContent.trim()}`;
  }
  return wanted === undefined ? state : state === wanted;
};
const shown = (page) => page.evaluate(panelState, { name: null });

// Waits until the panel shows `wanted`: the page is asked on every frame it
// renders (requestAnimationFrame), not after a fixed time.
const until = async (page, wanted, what) => {
  try {
    await page.waitForFunction(panelState, { name: null, wanted }, { timeout: 10000, polling: 'raf' });
  } catch (error) {
    throw new Error(`${what}: the panel shows ${await shown(page)}, not ${wanted} ("${await text(page)}") [${error.message.split('\n')[0]}]`);
  }
};

// Whether a path is a count action: the builder's (/rules/count) or a stored
// rule's on the Rules tab (/rules/:id/count).
const COUNT_PATH = /\/rules\/(\d+\/)?count$/;
const isCount = (request) => COUNT_PATH.test(new URL(request.url()).pathname);

// Waits for a promise for at most `ms`, then fails with what was awaited.
const within = (promise, what, ms = 10000) => {
  let timer;
  const limit = new Promise((resolve, reject) => {
    timer = setTimeout(() => reject(new Error(`${what}: not within ${ms / 1000}s`)), ms);
  });
  return Promise.race([promise, limit]).finally(() => clearTimeout(timer));
};

// Holds every count request until release() is called. entered resolves
// when the page's request has reached the route (it is in flight), settled
// when that request has ended in the page: answered or aborted.
const holdCounts = async (page) => {
  let release;
  let entered;
  let settled;
  const held = new Promise((resolve) => { release = resolve; });
  const reached = new Promise((resolve) => { entered = resolve; });
  const ended = new Promise((resolve) => { settled = resolve; });
  page.on('requestfinished', (request) => { if (isCount(request)) settled('finished'); });
  page.on('requestfailed', (request) => { if (isCount(request)) settled('failed'); });
  await answerCounts(page, async (route) => { entered(); await held; await route.continue().catch(() => {}); });
  return { release, reached, ended };
};

// The count of the rule as loaded: 2 of 3.
const counted = async (page) => {
  await press(page);
  await until(page, 'counted', 'Count records pressed');
  assert((await text(page)).includes('2 of 3 records you can read'), `the count says 2 of 3 (got "${await text(page)}")`);
};

// Every count request is answered by `answer` from now on.
const answerCounts = (page, answer) => page.route((url) => COUNT_PATH.test(url.pathname), answer);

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
    // The preview is fetched again for the new value; once it shows the new
    // value, the panel is still empty.
    await page.locator('[data-pf-rule-preview]').filter({ hasText: 'nobody' }).waitFor({ timeout: 10000 });
    assert((await shown(page)) === 'empty', `the panel stays empty (shows ${await shown(page)}: "${await text(page)}")`);
  },

  // A changed join choice (Advanced) empties the panel at once: the join is
  // part of what is counted.
  async joinChoiceClears(page) {
    await counted(page);
    await page.locator('details.pf-panel > summary').filter({ has: page.locator('xpath=..//input[@name="rule[join]"]') }).click();
    const choice = await page.locator('input[name="rule[join]"]:not(:checked)').first().getAttribute('value');
    const other = page.locator(`input[name="rule[join]"][value="${choice}"]`);
    await other.check();
    assert(await other.isChecked(), `the join ${choice} is chosen`);
    const now = await text(page);
    assert(!NUMBER.test(now), `after the join choice changed the panel still says "${now}"`);
    assert((await shown(page)) === 'empty', `the panel is empty (shows ${await shown(page)}: "${now}")`);
  },

  // While a count runs, the number of the count before is not shown.
  async inFlight(page) {
    await counted(page);
    const { release, reached } = await holdCounts(page);
    await press(page);
    await within(reached, 'the count request reaches the route');
    await until(page, 'pending', 'while the count runs');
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
    const { release, reached, ended } = await holdCounts(page);
    await press(page);
    await within(reached, 'the count request for Acme reaches the route');
    await value(page).fill('Globex');
    release();
    // The request for Acme has ended in the page (answered, or aborted by
    // the change); one more round trip lets its handlers run.
    await within(ended, 'the count request for Acme ends in the page');
    await page.evaluate(() => new Promise((resolve) => setTimeout(resolve, 0)));
    const now = await text(page);
    assert(!NUMBER.test(now), `the count asked for Acme filled the panel after the value became Globex: "${now}"`);
    await page.unrouteAll({ behavior: 'ignoreErrors' });
    await press(page);
    await until(page, 'counted', 'Count records pressed for Globex');
    assert((await text(page)).includes('1 of 3 records you can read'), `the count of Globex says 1 of 3 (got "${await text(page)}")`);
  }
};

// The Rules tab: one card per stored rule, each with its count control and panel.
const card = (page, name) => page.locator('.pf-rule').filter({ has: page.locator('b', { hasText: name }) });
const cardPanel = (page, name) => card(page, name).locator('[data-pf-rule-count]');
const cardText = async (page, name) => (await cardPanel(page, name).innerText()).replace(/\s+/g, ' ').trim();
const cardShown = (page, name) => page.evaluate(panelState, { name });
// Waits until the panel of the rule card `name` shows `wanted`, asked on
// every frame the page renders, as #until.
const untilCard = async (page, name, wanted, what) => {
  try {
    await page.waitForFunction(panelState, { name, wanted }, { timeout: 10000, polling: 'raf' });
  } catch (error) {
    throw new Error(`${what}: the panel of ${name} shows ${await cardShown(page, name)}, not ${wanted} [${error.message.split('\n')[0]}]`);
  }
};

const tabFlows = {
  // Each stored rule has its own control and panel: a count of one rule in
  // flight never leaves another rule's panel waiting, and a turned-off rule
  // is counted and says it applies to nobody now.
  async tabPanelsAreTheirOwn(page) {
    assert((await page.locator('button[data-pf-rule-count-button]').count()) >= 2, 'a control per stored rule');
    assert((await cardShown(page, 'Count probe')) === 'empty', 'no count before a press');
    const { release, reached } = await holdCounts(page);
    await card(page, 'Count probe').locator('button[data-pf-rule-count-button]').click();
    await within(reached, 'the count request of Count probe reaches the route');
    await untilCard(page, 'Count probe', 'pending', 'while Count probe is counted');
    await card(page, 'Test Rule').locator('button[data-pf-rule-count-button]').click();
    await untilCard(page, 'Test Rule', 'pending', 'Test Rule pressed while Count probe is counted');
    release();
    await untilCard(page, 'Test Rule', 'per_person', 'Test Rule, pressed second');
    await untilCard(page, 'Count probe', 'counted', 'Count probe, pressed first');
    const probe = await cardText(page, 'Count probe');
    assert(probe.includes('2 of 3 records you can read'), `Count probe says 2 of 3 (got "${probe}")`);
    assert(await card(page, 'Count probe').locator('[data-pf-rule-count-hint="off"]').count() === 1, 'the turned-off rule says so');
  },

  // A rule that compares the current user: pressed, it offers the people
  // who hold the set; the chosen one is counted for.
  async tabCountsForAHolder(page) {
    await card(page, 'Test Rule').locator('button[data-pf-rule-count-button]').click();
    await untilCard(page, 'Test Rule', 'per_person', 'Test Rule pressed');
    const ana = card(page, 'Test Rule').locator('label.pf-option', { hasText: 'Ana Krasniqi' }).locator('input[name="as_user_id"]');
    await ana.check();
    await card(page, 'Test Rule').locator('[data-pf-rule-count-picker] button[data-pf-rule-count-button][name="count"]').click();
    await untilCard(page, 'Test Rule', 'counted', 'counted for Ana');
    const now = await cardText(page, 'Test Rule');
    assert(/Ana Krasniqi/.test(now) && NUMBER.test(now), `the count for Ana names her and says a number (got "${now}")`);
  },

  // A press inside the panel, from the keyboard, keeps the focus in the
  // panel: the pressed control is replaced by the answer, the focus never
  // drops to the top of the page.
  async tabKeepsFocusInThePanel(page) {
    const rule = card(page, 'Test Rule');
    const focusInside = async (what) => {
      try {
        await rule.locator('[data-pf-rule-count]').evaluate((box) => new Promise((resolve, reject) => {
          const started = performance.now();
          const check = () => {
            if (box.contains(document.activeElement)) return resolve();
            if (performance.now() - started > 10000) return reject(new Error('timeout'));
            return requestAnimationFrame(check);
          };
          check();
        }));
      } catch (error) {
        const active = await page.evaluate(() => `${document.activeElement.tagName} ${document.activeElement.getAttribute('name') || ''}`);
        throw new Error(`${what}: the focus is on ${active}, not in the panel`);
      }
    };
    await rule.locator('button[data-pf-rule-count-button]').first().click();
    await untilCard(page, 'Test Rule', 'per_person', 'Test Rule pressed');
    await rule.locator('input[name="q"]').fill('Ana');
    await rule.locator('[data-pf-rule-count-picker] button[name="search"]').focus();
    await page.keyboard.press('Enter');
    await untilCard(page, 'Test Rule', 'per_person', 'a search from the keyboard');
    await focusInside('after Search');
    await rule.locator('label.pf-option', { hasText: 'Ana Krasniqi' }).locator('input[name="as_user_id"]').check();
    await rule.locator('[data-pf-rule-count-picker] button[data-pf-rule-count-button][name="count"]').focus();
    await page.keyboard.press('Enter');
    await untilCard(page, 'Test Rule', 'counted', 'Count for this person from the keyboard');
    await focusInside('after Count for this person');
  }
};

(async () => {
  const preview = await readPreview(args.log);
  assert(preview.rule_count && preview.rule_count.edit && preview.rule_count.tab, 'the preview app runs with --rule-count');
  const browser = await chromium.launch({ channel: 'chrome', headless: true });
  const failures = [];
  const runs = [...Object.entries(flows).map(([name, flow]) => [name, flow, preview.rule_count.edit]),
    ...Object.entries(tabFlows).map(([name, flow]) => [name, flow, preview.rule_count.tab])];
  for (const [name, flow, start] of runs) {
    const context = await browser.newContext({ viewport: { width: 1024, height: 768 } });
    const page = await context.newPage();
    try {
      await page.goto(`${preview.base}${start}`);
      await page.locator('button[data-pf-rule-count-button]').first().waitFor({ timeout: 10000 });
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
