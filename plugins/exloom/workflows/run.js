export const meta = {
  name: 'run',
  description: 'exloom: plan, build, test, review and fix this branch until it is ready to push or a person has to decide',
  whenToUse: 'Started by /exloom once the person has answered the start questions and approved the spec. Do not start it directly.',
  phases: [{ title: 'Plan' }, { title: 'Build' }, { title: 'Tests' }, { title: 'Review' }, { title: 'Fix' }, { title: 'Report' }],
}

const str = { type: 'string' }
const obj = (properties, required) => ({ type: 'object', properties, required })
const NEXT = obj({
  step: str, branch: str, head: str, base: str, root: str, folder: str, spec: str, plan: str, task: str, task_title: str, work_type: str,
  task_review: { type: 'boolean' }, round: { type: 'integer' }, reason: str, instructions: str, suite: { type: 'boolean' }, proof: { type: 'boolean' },
  reviewers: { type: 'array', items: obj({ agent: str, mode: str, from: str }, ['agent', 'mode']) },
  findings: { type: 'array', items: obj({ agent: str, cite: str, severity: str, reason: str }, ['cite', 'reason']) },
}, ['step'])
const TESTS = obj({ passed: { type: 'boolean' }, exit_code: { type: 'integer' }, output: str, from: str, proof: str, next: { type: 'object' } }, ['passed'])
const COMMIT = obj({ committed: { type: 'boolean' }, note: str, step: str, head: str, status: str, summary: str, next: { type: 'object' } }, ['committed'])
const BUILT = obj({ task: str, status: { type: 'string', enum: ['done', 'blocked'] }, note: str, commit: str, recorded: { type: 'boolean' } }, ['status', 'note'])
const PLANNED = obj({ plan: str, status: { type: 'string', enum: ['done', 'blocked'] }, note: str, recorded: { type: 'boolean' } }, ['plan', 'status', 'note'])
const LEFT = obj({ status: { type: 'string', enum: ['done', 'blocked'] }, note: str, generated: str }, ['status', 'note', 'generated'])
const DONE = obj({ status: { type: 'string', enum: ['done', 'blocked'] }, note: str }, ['status', 'note'])
const VERDICT = obj({
  verdict: { type: 'string', enum: ['APPROVED', 'REJECTED'] }, round_needed: { type: 'string', enum: ['YES', 'NO'] },
  head: str, mode: { type: 'string', enum: ['full', 'verify'] }, from: str, task: str, part: str,
  findings: { type: 'array', items: obj({
    severity: { type: 'string', enum: ['HIGH', 'MED', 'LOW'] }, scope: { type: 'string', enum: ['IN-SCOPE', 'PRE-EXISTING', 'ADDRESSED'] },
    cite: str, reason: str }, ['severity', 'scope', 'cite', 'reason']) },
  report: str, recorded: { type: 'boolean' }, note: str,
}, ['verdict', 'round_needed', 'head', 'mode', 'findings', 'report'])
const FIXED = obj({ status: { type: 'string', enum: ['fixed', 'needs-decision'] }, note: str }, ['status', 'note'])
const ENDED = obj({ status: str, step: str, reason: str }, ['status'])
const ASKED = obj({ items: { type: 'array', items: obj({ instruction: str, done: { type: 'boolean' }, evidence: str }, ['instruction', 'done']) } }, ['items'])

const PERSON = ['setup', 'branch', 'init', 'spec', 'spec-review', 'design', 'spec-approval', 'test-command', 'leftover', 'accept', 'accept-unproved', 'blocked']
const NOBODY = 'Nobody is there to answer a question: never ask one. '
const folder = args && typeof args === 'object' && typeof args.folder === 'string' ? args.folder : ''
const where = folder ? `\n\nThis job works in its own folder, ${folder}: a fresh checkout of the branch, where nothing is installed yet. Every command you run starts there. Install the project's dependencies before the first command that needs them.` : ''
const work = (prompt, opts) => agent(prompt + where, opts)
const skipped = []
let ahead = null   // the next step, brought back by the agent that ran last, so no agent is started only to ask
const next = () => agent(`Return the structured output with step "pending" and task "${skipped.map(s => s.task).join(',')}".`, { agentType: 'exloom:step-next', schema: NEXT, label: 'next step', effort: 'low' })
const tests = () => agent('Return the structured output with passed false.', { agentType: 'exloom:step-tests', schema: TESTS, label: 'tests', phase: 'Tests', effort: 'low' })
const commit = (phase) => agent('Return the structured output with committed false.', { agentType: 'exloom:step-commit', schema: COMMIT, label: 'commit records', phase, effort: 'low' })
const lines = (fs) => fs.map(f => `- ${f.cite}: ${f.reason}`).join('\n')
const blocking = (v) => ((v && v.findings) || []).filter(f => f.scope === 'IN-SCOPE' && f.severity !== 'LOW')
const RELOAD = "exloom's hooks did not answer for this run. If exloom was updated while this session was open, run /reload-plugins, then /exloom; otherwise run /exloom to see why. exloom needs Claude Code 2.1.353 or later (claude --version)"
const stop = (status, n, reason) => ({ status, step: n ? n.step : '', branch: n ? n.branch : '', folder, reason: reason || (n && n.reason) || '' })

function reviewPrompt(n, r) {
  if (r.mode === 'verify') {
    const prev = n.findings.filter(f => f.agent === r.agent)
    return `Verify fixes on branch ${n.branch}. Fix range: ${r.from}..${n.head}\nPrevious findings:\n${prev.length ? lines(prev) : 'none'}\n\nReturn every previous finding with its cite exactly as written above, even when the line has moved, with scope ADDRESSED or IN-SCOPE.\nReturn head ${n.head}, mode verify, from ${r.from}.`
  }
  let p = `Review branch ${n.branch} at ${n.head}. Diff: git diff ${n.base}...${n.head}\n`
  if (n.spec && n.spec !== 'none') p += `Spec: ${n.spec}\n`
  if (r.part) p += `\nReview only these files, part ${r.part} of the branch; other reviews read the rest:\n${r.files.join('\n')}\n`
  return p + `\nReturn head ${n.head}, mode full${r.part ? `, part "${r.part}"` : ''}.`
}
const review = (n, r) => work(reviewPrompt(n, r), { agentType: `exloom:${r.agent}`, schema: VERDICT, label: `${r.agent} (${r.mode})`, phase: 'Review' })

const asked = (n, lead) => n.instructions ? `\n${lead}\n${n.instructions}` : ''
async function notDone(n) {
  const c = await work(`The person asked for these along with the work on branch ${n.branch}:\n${n.instructions}\n\nFor each line say whether the branch does it, judged from git diff ${n.base}...HEAD and the code, never from a commit message or a checkbox under .claude/reviews. A line about how the work is done, which a diff cannot show, counts as done. Change nothing.`,
    { schema: ASKED, label: 'what the person asked for', phase: 'Build', effort: 'low' })
  return c && Array.isArray(c.items) ? c.items.filter(i => !i.done).map(i => `- ${i.instruction}${i.evidence ? ` (${i.evidence})` : ''}`).join('\n') : null
}

const taskTests = (n, what) => agent(`Return the structured output with passed false and from "${n.head}".`, { agentType: 'exloom:step-tests', schema: TESTS, label: `${what || `task ${n.task}`} tests`, phase: what ? 'Fix' : 'Build', effort: 'low' })
async function buildTask(n) {
  const what = n.task
    ? `Execute task ${n.task}${n.task_title ? ` (${n.task_title})` : ''} of the plan ${n.plan} on branch ${n.branch}. Spec: ${n.spec}.`
    : `Make the change that ${n.spec && n.spec !== 'none' ? `the spec ${n.spec} describes` : `the checklist .claude/reviews/${n.branch}.md describes`} on branch ${n.branch}, with its tests, and commit it.`
  const bug = n.work_type === 'bug fix' ? '\nThis is a bug fix: load the skill exloom:fixing-bugs with the Skill tool and follow its steps 1 to 4: reproduce the bug, write the failing test first, and commit the test and the fix together. Put the root-cause line in the commit message.' : ''
  const b = await work(`${what}${bug}${asked(n, 'The person also asked for this along with the work; do what belongs to this change:')}\nReturn task "${n.task}".`, { agentType: 'exloom:builder', schema: BUILT, label: n.task ? `task ${n.task}` : 'build', phase: 'Build' })
  if (!b || b.status !== 'done') {
    if (!n.task) return stop('person', n, `the build is blocked: ${b ? b.note : 'the builder did not finish'}`)
    skipped.push({ task: n.task, note: b ? b.note : 'the builder did not finish' })
  }
  let c = null
  if (b && b.status === 'done' && n.task) {
    c = await taskTests(n)
    if (c && !c.passed) {
      const f = await work(`The tests task ${n.task} added or changed fail on branch ${n.branch}. Their output ends:\n${c.output}\n\nFind the cause, fix it and commit. Do not weaken or delete a test to make it pass.\nReturn task "".`, { agentType: 'exloom:builder', schema: BUILT, label: `task ${n.task} tests`, phase: 'Build' })
      if (f && f.commit) b.commit = f.commit
      c = await taskTests(n)
    }
    if (!c || !c.passed) { skipped.push({ task: n.task, note: `its tests fail:\n${c ? c.output : '(no result)'}` }); return null }
  }
  if (!b || b.status !== 'done' || !n.task || !n.task_review) { ahead = c && c.passed && c.next; return null }
  let v = await work(`Review task ${n.task} of ${n.plan}. Diff: git diff ${n.head}..${b.commit}\n\nReturn head ${b.commit}, mode full, task "${n.task}".`,
    { agentType: 'exloom:l1-reviewer', schema: VERDICT, label: `l1-reviewer task ${n.task}`, phase: 'Review' })
  for (let round = 1; v && v.verdict === 'REJECTED' && round <= 2; round++) {
    const from = v.head
    await work(`Fix these review findings on branch ${n.branch}, round ${round}. Findings, verbatim:\n${lines(blocking(v))}\nRulings that allow more than a minimal fix:\nnone`,
      { agentType: 'exloom:fixer', label: `fix task ${n.task}, round ${round}`, phase: 'Fix' })
    v = await work(`Verify fixes for task ${n.task} on branch ${n.branch}. Fix range: ${from}..HEAD\nPrevious findings:\n${lines(blocking(v))}\n\nReturn head as the commit git rev-parse HEAD prints, mode verify, from ${from}, task "${n.task}".`,
      { agentType: 'exloom:l1-reviewer', schema: VERDICT, label: `l1-reviewer task ${n.task} (verify)`, phase: 'Review' })
  }
  if (!v || v.verdict === 'REJECTED') skipped.push({ task: n.task, note: `its review is not approved:\n${lines(blocking(v))}` })
  return null
}

async function main() {
let askedChecked = false, unconfirmed = '', doneAgain = false
let last = '', repeats = 0, failedTests = 0, failedSmoke = 0, notPushed = 0, fixedAt = '', fixerSaid = '', proving = null
for (let i = 0; i < 120; i++) {
  const n = (!skipped.length && ahead) || await next(); ahead = null
  if (n && folder && n.folder !== folder) return stop('stuck', n, n.folder ? `this run was started for the folder ${folder} but its steps are read from ${n.folder}; run /exloom again` : RELOAD)
  if (!n || !n.step || n.step === 'pending') return stop('stuck', n, RELOAD)
  const key = `${n.step}|${n.head}|${n.task || ''}|${n.round || 0}`
  repeats = key === last ? repeats + 1 : 0; last = key
  if (repeats >= 2) return stop('stuck', n, `the step "${n.step}" did not move the branch forward: ${n.reason}`)
  if (proving && (PERSON.includes(n.step) || ['proof', 'push'].includes(n.step))) { await proving; last = ''; continue }
  if (PERSON.includes(n.step)) return { ...stop('person', n), findings: n.findings || [] }
  if (n.step === 'push' && unconfirmed) {   // never ready while something asked for is undone; the builder gets one more go first
    unconfirmed = (await notDone(n)) ?? '- the run could not check what the person asked for'
    if (unconfirmed && !doneAgain) {
      doneAgain = true
      await work(`On branch ${n.branch} the person asked for these along with the work, and they are still not done:\n${unconfirmed}\nDo each one and commit. Never edit .claude/reviews.\nReturn task "".`, { agentType: 'exloom:builder', schema: BUILT, label: 'what the person asked for', phase: 'Build' })
      last = ''; continue
    }
  }
  if ((n.step === 'build' && !n.task || n.step === 'push') && (skipped.length || unconfirmed)) return stop('person', { ...n, step: 'blocked' }, `the rest is built, but not:\n${[...skipped.map(s => `- task ${s.task}: ${s.note}`), unconfirmed].filter(Boolean).join('\n')}`)

  if (n.step === 'commit') { ahead = ((await commit('Report')) || {}).next; continue }
  if (n.step === 'commit-work') {
    phase('Build')
    await work(`Commit the uncommitted changes on branch ${n.branch} that are outside .claude/reviews, staging files by name, with a message that says what they are. Run git status first. Every untracked file or folder is one of two things: work, which you commit, or something a tool generated (installed dependencies, package metadata, build output, caches, test reports), which you never commit and never add to .gitignore. Return in "generated" the path of each generated one as git status prints it, one per line, or an empty string when there is none; a person is then asked about each. ${NOBODY}`, { agentType: 'exloom:builder', schema: LEFT, label: 'commit work', phase: 'Build', effort: 'low' })
    continue
  }
  if (n.step === 'plan') {
    phase('Plan')
    const p = await work(`Write the plan for the spec ${n.spec} on branch ${n.branch}.${asked(n, 'The person also asked for this along with the work. Follow each line that is a rule for the plan, and give every other line a task:')}`, { agentType: 'exloom:planner', schema: PLANNED, label: 'plan', phase: 'Plan' })
    if (!p || p.status !== 'done' || !p.recorded) return stop('person', n, `no plan was recorded: ${p ? p.note : 'the planner did not finish'}`)
    continue
  }
  if (n.step === 'build') {
    phase('Build')
    const halted = await buildTask(n)
    if (halted) return halted
    continue
  }
  if (n.instructions && !askedChecked && ['tests', 'smoke', 'proof', 'review', 'push'].includes(n.step)) {
    askedChecked = true
    phase('Build')
    let open = await notDone(n)
    const worked = !!open
    if (open) {
      await work(`On branch ${n.branch} the person asked for these along with the work, and they are not done:\n${open}\nDo each one you can and commit. Never edit .claude/reviews: a finding listed there is done once the code no longer has the problem. Say in note which you could not do, and why.\nReturn task "".`,
        { agentType: 'exloom:builder', schema: BUILT, label: 'what the person asked for', phase: 'Build' })
      open = await notDone(n)
    }
    unconfirmed = open === null ? '- the run could not check what the person asked for' : open
    if (worked || unconfirmed) { last = ''; continue }   // nothing changed otherwise, so the step in hand still stands
  }
  if (n.step === 'tests') {
    phase('Tests')
    const t = await tests()
    if (t && t.passed) { failedTests = 0; ahead = t.next; continue }
    if (++failedTests > 3 || (t && /fail at the base \S+ too/.test(t.output))) return stop('person', n, `the pinned tests fail and this branch did not fix them:\n${t ? t.output : ''}`)
    const b = await work(`The pinned test command failed on branch ${n.branch}. Its output ends:\n${t ? t.output : '(none)'}\n\nFind the cause, fix it and commit. If there are uncommitted changes, commit them first. Do not weaken or delete a test to make it pass.\nReturn task "".`,
      { agentType: 'exloom:builder', schema: BUILT, label: 'fix failing tests', phase: 'Tests' })
    if (!b || b.status !== 'done') return stop('person', n, `the pinned tests fail and could not be fixed: ${b ? b.note : ''}\n${t ? t.output : ''}`)
    last = ''
    continue
  }
  if (n.step === 'smoke') {
    phase('Tests')
    if (++failedSmoke > 5) return stop('stuck', n, 'the smoke test could not be recorded')
    await work(`Load the skill exloom:smoke-test with the Skill tool and follow it for branch ${n.branch} (spec ${n.spec}). The recorder is ${n.root}/scripts/record-smoke.sh. ${NOBODY}${failedSmoke <= 3 ? 'If the smoke test fails, fix the cause in the code, commit, and say so.' : 'It has failed three times: change no code, run it once more through the recorder, and leave the failed result recorded for the person.'}`, { schema: DONE, label: 'smoke test', phase: 'Tests' })
    last = ''
    continue
  }
  const prove = () => agent('Return the structured output with passed false and proof "yes".', { agentType: 'exloom:step-tests', schema: TESTS, label: 'proof', phase: 'Tests', effort: 'low' })
  if (n.step === 'proof') { phase('Tests'); await (proving || prove()); continue }
  if (n.step === 'review') {
    phase('Review')
    const l1 = n.reviewers.find(r => r.agent === 'l1-reviewer')
    const rest = n.reviewers.filter(r => r.agent !== 'l1-reviewer')
    if (!l1 && !rest.length) return stop('stuck', n, `a review is needed but no reviewer has anything to read: ${n.reason}`)
    const parts = l1 && l1.parts && l1.parts.length ? l1.parts.map((files, i) => ({ ...l1, files, part: `${i + 1}/${l1.parts.length}` })) : (l1 ? [l1] : [])
    if (!proving && (n.proof || /no proof run/.test(n.reason))) proving = prove().finally(() => { proving = null })
    const all = await parallel([...parts, ...rest].map(r => () => review(n, r)))
    const l1v = all.slice(0, parts.length), miss = l1v.findIndex(v => !(v && v.recorded))
    if (l1 && miss >= 0) return stop('stuck', n, `no verdict was recorded for l1-reviewer${parts[miss].part ? `, part ${parts[miss].part}` : ''}: ${l1v[miss] ? l1v[miss].note || '' : 'it did not return one'}`)
    const lost = all.slice(parts.length).map((v, i) => v && v.recorded ? '' : rest[i].agent).filter(Boolean)
    if (lost.length) return stop('stuck', n, `no verdict was recorded for ${lost.join(', ')}`)
    continue
  }
  if (n.step === 'fix') {
    phase('Fix')
    if (!n.findings.length) return stop('stuck', n, `a fix is needed but no open finding is recorded: ${n.reason}`)
    const decide = async (why) => {   // the rest of the work is done first, so the person is asked everything once
      if (n.suite) await tests()
      if (proving) await proving; else if (n.proof || /no proof run/.test(n.reason)) await prove()
      return { ...stop('person', { ...n, step: 'accept' }, `${why}\n${fixerSaid}`), findings: n.findings }
    }
    if (fixedAt === n.head) return decide('the fixer changed nothing for a finding the reviewer still holds open. The fixer said:')
    fixedAt = n.head
    const fx = await work(`Fix these review findings on branch ${n.branch}, round ${n.round}. Findings, verbatim:\n${lines(n.findings)}\nRulings that allow more than a minimal fix:\nnone`,
      { agentType: 'exloom:fixer', schema: FIXED, label: `fix, round ${n.round}`, phase: 'Fix', ...(n.round >= 3 ? { model: 'opus' } : {}) })
    fixerSaid = String((fx && fx.note) || '').slice(0, 1500)
    const c = await taskTests(n, 'fix')
    if (c && !c.passed) await work(`The tests the fix on branch ${n.branch} touched fail. Their output ends:\n${c.output}\n\nFind the cause, fix it and commit. Do not weaken or delete a test to make it pass.\nReturn task "".`, { agentType: 'exloom:builder', schema: BUILT, label: `fix round ${n.round} tests`, phase: 'Fix' })
    if (fx && fx.status === 'needs-decision') return decide('the fixer says a finding needs a decision, not a fix:')
    last = ''
    continue
  }
  if (n.step === 'push') {
    phase('Report')
    const c = await commit('Report')
    if (c && c.step && c.step !== 'push') { if (++notPushed > 3) return stop('stuck', n, `after the records were committed the next step is still ${c.step}, not push`); last = ''; continue }
    const did = !n.instructions ? '' : `\nAsked along with the work, and done:\n${n.instructions}`
    return { status: 'ready', step: 'push', branch: n.branch, folder, reason: '', summary: (c ? c.summary : '') + did, line: c ? c.status : '' }
  }
  return stop('stuck', n, `exloom:run has no rule for the step "${n.step}"`)
}
return { status: 'stuck', step: '', branch: '', folder, reason: 'the run reached its step limit' }
}
let result
try { result = await main() } catch (e) { result = { status: 'stuck', step: '', branch: '', folder, reason: `the run failed: ${String((e && e.message) || e).slice(0, 250)}` } }
const said = (v) => JSON.stringify(String(v || '').replace(/\s+/g, ' ').slice(0, 300))
await agent(`Return the structured output with status ${said(result.status)}, step ${said(result.step)} and reason ${said(result.reason)}.`,
  { agentType: 'exloom:step-end', schema: ENDED, label: 'end', phase: 'Report', effort: 'low' })
return result
