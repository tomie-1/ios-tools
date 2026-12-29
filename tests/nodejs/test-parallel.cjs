'use strict'
const { Worker, isMainThread, parentPort } = require('node:worker_threads')
const assert = require('node:assert/strict')
const { once } = require('node:events')

function work() {
  const bytes = Uint8Array.from([
    0, 97, 115, 109, 1, 0, 0, 0, 1, 5, 1, 96, 0, 1, 127, 3, 2, 1, 0,
    7, 5, 1, 1, 102, 0, 0, 10, 6, 1, 4, 0, 65, 42, 11,
  ])
  for (let round = 0; round < 10; round++) {
    const f = new WebAssembly.Instance(new WebAssembly.Module(bytes)).exports.f
    let total = 0
    for (let i = 0; i < 100000; i++) total += f()
    assert.equal(total, 4200000)
    const list = Array.from({ length: 5000 }, (_, i) => ({ n: i }))
    assert.equal(list.reduce((s, v) => s + v.n, 0), 12497500)
  }
}

if (isMainThread) {
  const tasks = Array.from({ length: 3 }, () => {
    const w = new Worker(__filename)
    return once(w, 'message')
  })
  work()
  Promise.all(tasks).then((results) => {
    assert.deepEqual(results, [[42], [42], [42]])
    console.log('parallel ok')
  })
} else {
  work()
  parentPort.postMessage(42)
}
