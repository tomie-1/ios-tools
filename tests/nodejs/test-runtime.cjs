// Run directly with each candidate. No npm, network, or permanent files.
'use strict'
const assert = require('node:assert/strict')
const fs = require('node:fs')
const cp = require('node:child_process')
const { Worker } = require('node:worker_threads')
const { once } = require('node:events')

const tests = []
function check(name, fn) { tests.push([name, fn]) }
function run(program, args, opts = {}) {
  const r = cp.spawnSync(program, args, {encoding:'utf8', timeout:15000, ...opts})
  if (r.error) throw r.error
  assert.equal(r.status, 0, r.signal || r.stderr || 'child exited nonzero')
  return r.stdout.trim()
}
function wasm() {
  const bytes = Uint8Array.from([0,97,115,109,1,0,0,0,1,5,1,96,0,1,127,3,2,1,0,7,5,1,1,102,0,0,10,6,1,4,0,65,42,11])
  return new WebAssembly.Instance(new WebAssembly.Module(bytes)).exports.f()
}
check('JIT', () => {
  const output = run(process.execPath, ['--trace-opt','-e',`
    function hotLoop(n) {
      let x=13
      for(let i=0;i<n;i++) x=(Math.imul(x,1664525)+1013904223)|0
      return x
    }
    for(let i=0;i<8;i++) console.log(hotLoop(1000000))
  `])
  assert.match(output, /completed (?:optimizing|compiling).*hotLoop.*(?:TURBOFAN|MAGLEV)/i)
})
check('WebAssembly', () => assert.equal(wasm(),42))
async function workerProbe(withWasm) {
  const worker = new Worker(`require('node:worker_threads').parentPort.postMessage(${withWasm ? `(${wasm})()` : "42"})`, {eval:true})
  try {
    const [answer] = await once(worker,'message', {signal:AbortSignal.timeout(10000)})
    assert.equal(answer,42)
  } finally { await worker.terminate() }
}
for (const mode of ['worker', 'worker + WASM']) {
  check(mode, () => {
    if (mode !== 'worker' && typeof WebAssembly === 'undefined') throw Error('WASM unavailable')
    for (let i = 1; i <= 5; ++i) {
      try { assert.equal(run(process.execPath,[__filename,'--worker-probe',mode]),'ok') }
      catch (e) { throw Error('attempt ' + i + ': ' + e.message.split('\n')[0]) }
    }
  })
}
check('Inspector session', () => {
  const session = new (require('node:inspector').Session)()
  session.connect()
  session.disconnect()
})
check('zh-CN ICU', () => assert.equal(Intl.DateTimeFormat.supportedLocalesOf(['zh-CN']).length,1))
check('SQLite without flags', () => {
  const db = new (require('node:sqlite').DatabaseSync)(':memory:')
  try { assert.equal(db.prepare('SELECT 42 AS n').get().n,42) } finally { db.close() }
})
check('shell', () => assert.equal(run('/bin/sh',['-c','echo ok']),'ok'))
check('env node', () => assert.equal(run('/usr/bin/env',['node','-v']),process.version))
check('explicit cwd', () => {
  assert.equal(run(process.execPath,['-p','process.cwd()'],{cwd:process.cwd()}),process.cwd())
})
check('temporary cwd identity', () => {
  const dir = fs.mkdtempSync('/var/mobile/ios-tools-')
  try {
    fs.writeFileSync(dir+'/probe','ok')
    const child = "process.stdout.write(require('fs').readFileSync('probe','utf8'))"
    for (const cwd of [dir,fs.realpathSync(dir)]) {
      assert.equal(run(process.execPath,['-e',child],{cwd}),'ok')
    }
    const missing = cp.spawnSync(process.execPath,['-v'],{cwd:dir+'/missing',timeout:5000})
    assert.equal(missing.error?.code,'ENOENT')
  } finally {
    fs.rmSync(dir,{recursive:true,force:true})
    assert.equal(fs.existsSync(dir),false,'fs.rmSync must remove RootHide virtual directory')
  }
})
check('fs.cpSync and fs.rmSync on RootHide', () => {
  const src = fs.mkdtempSync('/var/mobile/ios-tools-cp-')
  const dst = src + '-copy'
  try {
    fs.writeFileSync(src + '/file.txt', 'hello-roothide')
    fs.cpSync(src, dst, { recursive: true, preserveTimestamps: true })
    assert.equal(fs.readFileSync(dst + '/file.txt', 'utf8'), 'hello-roothide')
  } finally {
    fs.rmSync(src, { recursive: true, force: true })
    fs.rmSync(dst, { recursive: true, force: true })
  }
  assert.equal(fs.existsSync(src), false)
  assert.equal(fs.existsSync(dst), false)
})
async function main() {
  console.log(process.version,process.platform,process.arch)
  for (const [name,fn] of tests) {
    try { await fn(); console.log('PASS',name) }
    catch (e) { process.exitCode=1; console.log('FAIL',name,e.code || e.message.split('\n')[0]) }
  }
}
const result = process.argv[2] === '--worker-probe' ? workerProbe(process.argv[3] === "worker + WASM").then(()=>console.log('ok')) : main()
result.catch(e=>{ console.error(e); process.exitCode=1 })
