// Only test the changed learning and gloss flows. Run via Tools/trial.py --quality-test.
const { chromium }=require(process.env.ECHO_PLAYWRIGHT || 'playwright')
const assert=require('node:assert/strict')
const path=require('node:path'), fs=require('node:fs')
const output=path.join(__dirname,'..','build','quality')
fs.mkdirSync(output,{recursive:true})

async function test(url){
  assert(/^http:\/\/127\.0\.0\.1:[0-9]+\/[\w-]+$/.test(url))
  const browser=await chromium.launch({channel:process.env.ECHO_BROWSER||'msedge',headless:true})
  const context=await browser.newContext({viewport:{width:1080,height:760}})
  context.setDefaultTimeout(7500)
  const page=await context.newPage()
  const errors=[]
  page.on('pageerror',e=>errors.push(e.message))
  const find=a=>page.locator('[data-a="'+a+'"]')
  const idle=async()=>{
    await page.waitForFunction(()=>!busy)
    assert.deepEqual(errors,[])
    assert.equal(await page.locator('#notice').innerText().then(s=>s.includes('未识别')),false)
  }
  const tap=async a=>{await find(a).first().click();await idle()}
  const state=()=>page.evaluate(()=>db)
  const snap=name=>page.screenshot({path:path.join(output,name+'.png')})
  try {
    await page.goto(url)
    await page.locator('#body').waitFor()
    await page.locator('#body').fill('She showed interest in music. The bank pays interest monthly. A lantern glowed.')
    await tap('commit')
    await page.getByRole('button',{name:'interest',exact:true}).first().click()
    await idle()
    await page.locator('#meaning').fill('兴趣')
    const other=await context.newPage()
    other.on('pageerror',e=>errors.push(e.message))
    try {
      await other.goto(url)
      await other.getByRole('button',{name:'interest',exact:true}).last().click()
      await other.locator('#meaning').waitFor()
      assert.notEqual((await state()).selectionID,await other.evaluate(()=>db.selectionID))
      for(const action of ['save','custom']){
        await tap(action)
        assert.match(await page.locator('#notice').innerText(),/重新打开/)
        assert.equal(await page.locator('#meaning').inputValue(),'兴趣')
      }
      assert.equal(await other.evaluate(async()=>(await api('load')).cards.length),0)
    } finally { await other.close() }
    console.log('PASS: stale tab cannot save either a dictionary choice or a custom meaning')
    for(const [i,word] of ['兴趣','利息'].entries()){
      await page.getByRole('button',{name:'interest',exact:true}).nth(i).click()
      await idle()
      const input=page.locator('#meaning')
      assert(await find('custom').isDisabled())
      await input.fill(word)
      assert.equal(await page.locator('#savePreview').innerText(),'将保存 · '+word)
      if(i===1)await snap('personal')
      await tap('custom')
    }
    let data=await state()
    assert.deepEqual(data.cards.map(c=>c.meaning).sort(),['兴趣','利息'].sort())
    assert.equal(new Set(data.cards.map(c=>c.id)).size,2)
    await page.getByRole('button',{name:'lantern',exact:true}).click()
    await idle()
    await page.locator('#side summary').filter({hasText:'词典详情'}).click()
    await tap('apply')
    const selected=(await state()).options[0]
    assert.equal(await page.locator('#meaning').inputValue(),selected.meaning)
    await tap('custom')
    assert.equal((await state()).cards[0].id,selected.id)
    await tap('edit')
    await page.locator('#body').fill('Only the title remains.')
    await tap('commit')
    await tap('reopen')
    data=await state()
    assert.equal(data.cards.length,3)
    assert(data.cards.every(c=>c.sources[0].number===1))
    console.log('PASS: personal fine meanings, dictionary copy reuses ID, V1 survives edit and reload')
    await tap('quiz')
    await tap('configure')
    await page.locator('#mode').selectOption('exam')
    await page.locator('#limit').fill('2')
    await page.locator('#style').selectOption('spell')
    await tap('planSave')
    for(let i=0;i<2;i++){
      await tap('begin');await tap('reveal')
      await find('rate').filter({hasText:'认识'}).last().click()
      await idle()
    }
    await tap('quiz');await tap('tomorrow')
    const agenda=(await state()).agenda
    assert.equal(agenda.due,2)
    assert.match(agenda.next,/拼写练习/)
    assert.doesNotMatch(await page.locator('body').innerText(),/address|hypothesis/i)
    await tap('begin')
    const first=(await state()).lesson.id
    await tap('quiz');await tap('reopen')
    assert.doesNotMatch(await page.locator('body').innerText(),/address|hypothesis/i)
    await tap('begin')
    assert.equal((await state()).lesson.id,first)
    await tap('reveal');await snap('spelling-help');await tap('giveUp')
    data=await state()
    assert.equal(data.status,'未掌握')
    assert.equal(data.result.attempt.detail.gaveUp,true)
    assert(!data.result.attempt.detail.typed)
    assert.equal(data.agenda.reviewed,1)
    await tap('begin');await tap('giveUp')
    data=await state()
    assert.equal(data.agenda.reviewed,2)
    assert.equal(data.agenda.learned,0)
    await tap('retry');await tap('giveUp')
    assert.equal((await state()).answers,4)
    console.log('PASS: no preview leaks, resume, reveal hint, two give-ups, voluntary retry, quota unchanged')
    // Seed today's larger pool by going through the real Swift and persistence APIs.
    await page.evaluate(async()=>{
      await send('configure',{plan:{...db.plan,limit:60}})
      for(let i=0;i<59;i++){
        await send('review');await send('reveal');await send('answer',{kind:'unknown'})
      }
    })
    await tap('quiz')
    for(const kind of ['weak','today','spelling']){
      const picker=page.locator('#batch-'+kind)
      assert.deepEqual(await picker.locator('option').allTextContents(),['1–30','31–60','61'])
      await picker.selectOption('2')
      await page.locator('[data-a="practice"][data-i="'+kind+'"]').click()
      await idle()
      assert.equal((await state()).batch,'61')
      await tap('quiz')
    }
    await page.locator('#batch-spelling').selectOption('1')
    await page.locator('[data-a="practice"][data-i="spelling"]').click()
    await idle()
    const ids=new Set()
    for(let i=0;i<30;i++){
      if(i)await tap('practiceNext')
      const q=(await state()).lesson
      ids.add(q.item.sense.id)
      await tap('giveUp')
    }
    assert.equal(ids.size,30)
    await tap('nextBatch')
    data=await state()
    assert.equal(data.batch,'61')
    assert(!ids.has(data.lesson.item.sense.id))
    assert.equal(data.agenda.reviewed,2)
    assert.equal(data.agenda.learned,59)
    await tap('quiz')
    await snap('batches')
    console.log('PASS: 61-item pool in all modes, 30 distinct items, next batch reaches item 61 without editing official counts')
  } catch(e) {
    await snap('failure')
    console.error((await page.locator('#notice').innerText().catch(()=>'')), errors)
    throw e
  } finally {await browser.close()}
}
test(process.argv[2]).catch(e=>{console.error(e);process.exitCode=1})
