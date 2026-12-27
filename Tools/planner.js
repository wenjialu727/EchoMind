// Trial controls. The Swift process owns the queue, clocks, answer validation and records.
const defaultPlan={mode:'mixed',book:'basic',limit:10,preferred:3,pace:'regular',spelling:false}
const modes={mixed:'混合学习',personal:'仅生词本',exam:'仅词书'}
const formats={introduction:'新词学习',choice:'原句辨义',recall:'主动回忆',spelling:'拼写练习'}
const picker=(id,values,current)=>'<select id="'+id+'">'+Object.entries(values).map(([key,name])=>
 '<option value="'+esc(key)+'"'+(key===current?' selected':'')+'>'+esc(name)+'</option>').join('')+'</select>'
function dashboard(){
 tabs('quiz')
 const a=db.agenda,p=db.plan,done=a.learned+a.reviewed
 const meter=(name,n)=>'<div><strong>'+n+'</strong><small>'+name+'</small></div>'
 const top=heading('剩余 '+db.due+' 项',a.date+'　/　'+(p?modes[p.mode]:'个人复习')+(a.simulated?' · 模拟第 '+(a.simulated+1)+' 天':''))
 const summary='<div class="meter">'+meter(a.due?'复习后可新学':'待新学',a.fresh)+meter('待复习',a.due)+meter('已完成',done)+'</div>'
 const next=db.due?row(btn('begin',a.resumed?'继续上次学习':a.due?'开始复习':'开始新学','primary')+'<small>'+esc(a.next)+'</small>'):
 '<p>'+(done?'今天的任务已完成。':'暂无待学内容。可以制定计划或从文章中收藏词义。')+'</p>'
 const progress=p?card(row('<h2>'+(p.mode==='personal'?'我的生词本':esc(db.titles[p.book]))+'</h2>'+btn('configure','调整计划'))+
   (a.total?'<progress max="'+a.total+'" value="'+a.covered+'"></progress><p>已接触 '+a.covered+' / '+a.total+' 个词头</p>':'')+
   '<small>每日新学 '+p.limit+' 项'+(p.mode==='mixed'?' · 个人优先 '+p.preferred+' 项':'')+' · '+(p.pace==='regular'?'稳步':'考前')+'</small>'):
   card('<h2>制定考试学习计划</h2><p>选一本考试词书，也可以混合自己收藏的生词。</p>'+btn('configure','设置学习计划','primary'))
 const records=done?card('<h2>今天的记录</h2>'+a.today.map(record=>'<div class="logline">'+row('<b class="eng">'+esc(record.term)+'</b><span>'+(record.new?'新学 · ':'')+esc(record.result)+'</span>')+'<small>'+esc(record.meaning)+' · 下次 '+esc(record.next)+'</small></div>').join('')):''
 $('page').innerHTML=top+card(summary+next)+progress+records
 const practice=(kind,title)=>{
   const list=db.batches?.[kind]
   const select=list?'<label>'+title+' · 选择范围'+picker('batch-'+kind,list,'0')+'</label>':''
   return select+btn('practice',title,'full',kind)
 }
 $('side').innerHTML=card(row('<h2>自由加练</h2>'+btn('browse','词书浏览'))+
   '<p>待巩固 '+a.weak+' 项 · 已练 '+a.practiced+' 次</p><small>今日首答待巩固的词中，已有 '+a.corrected+' 项加练通过（含提示）。</small>'+
   (a.weak?practice('weak','错词巩固'):'')+(a.canRecap?practice('today','今日回顾'):'')+
   (a.canSpell?practice('spelling','拼写加练'):'')+
   '<small>加练保留已完成的首答和日期。提前看到答案会影响当天独立判定。</small>')+
   card('<h2>观察跨日排程</h2><p>仅供临时试用。推进一天后，到期任务排在新学之前。</p>'+btn('tomorrow','模拟次日')+
   '<p><small>只推进本次试用时钟。关闭试用后清空记录，不改变系统时间。</small></p>')
}
function planForm(prefill){
 const p={...defaultPlan,...db.plan,...prefill}
 $('page').innerHTML=heading('学习计划','PLAN  /  选择今天的目标')+card(
   '<label>学习来源'+picker('mode',modes,p.mode)+'</label><label id="bookRow">考试词书'+picker('exam',db.titles,p.book)+'</label>'+
   '<label>每日新学上限（0 表示只复习）<input id="limit" type="number" min="0" max="100" value="'+p.limit+'"></label>'+
   '<label id="priorityRow">个人优先名额<input id="preferred" type="number" min="0" max="'+p.limit+'" value="'+p.preferred+'"></label>'+
   '<label>复习节奏'+picker('pace',{regular:'稳步 · 1 / 3 / 7 / 14 / 30 天',intensive:'考前 · 1 / 2 / 4 / 7 / 15 天'},p.pace)+'</label>'+
   '<label>到期复习方式'+picker('style',{normal:'原句辨义或主动回忆',spell:'拼写测试'},p.spelling?'spell':'normal')+'</label>'+
   row(btn('quiz','取消')+btn('planSave','保存计划','primary')))
 $('side').innerHTML=card('<h2>先复习，再新学</h2><p>新学额度在不同词书之间共享。已到期的项目另计。</p><p>同一义项只安排一次，优先展示你的原句。切换词书会保留学习记录。</p>'+btn('browse','浏览全部词书','full')+(db.plan?btn('disablePlan','停用计划，回到个人复习','full'):''))
 function visibility(){
  $('priorityRow').hidden=$('mode').value!=='mixed'
  $('bookRow').hidden=$('mode').value==='personal'
 }
 $('mode').onchange=visibility;visibility()
 $('limit').onchange=()=>{
  const n=Math.max(0,Math.min(100,Number($('limit').value)))
  $('preferred').max=n
  $('preferred').value=Math.min(Number($('preferred').value),n)
 }
}
async function browse(kind,query='',start=0){
 const list=await api('browse',{kind,text:query,first:start})
 $('page').innerHTML=heading('考试词书','LIBRARY  /  已接触 '+list.covered+' 词')+card(
  picker('category',db.titles,kind)+row('<input id="search" placeholder="搜索单词或中文释义" value="'+esc(query)+'">'+btn('lookup','查询'))+
  '<small>共 '+list.matches+' 项 · 已接触表示至少学过一个指定义项。</small>'+
  list.entries.map(s=>'<div class="logline">'+row('<b class="eng">'+esc(s.term)+'</b><small>'+(s.learned?'已接触':'未学')+'</small>'+
  btn(s.paused?'resumeTerm':'pauseTerm',s.paused?'恢复':'暂停','',s.id))+'<p>'+esc(s.part)+'　'+esc(s.meaning)+'</p></div>').join('')+
  row((list.start?btn('turn','上一页','',Math.max(0,start-30)):'')+(list.start+list.entries.length<list.matches?btn('turn','下一页','',start+30):'')))
 $('search').onkeydown=e=>{if(e.key==='Enter')run(()=>browse(kind,$('search').value))}
 $('category').onchange=e=>run(()=>browse(e.target.value))
 $('side').innerHTML=card('<h2>'+esc(db.titles[kind])+'</h2><p>词书按 ECDICT 标签筛选。六级增补排除四级已收词，综合词书合并两本。</p>'+
  btn('useBook','用这本制定计划','primary full',kind)+btn('quiz','返回今日学习','full'))
 $('page').dataset.offset=String(list.start)
 window.scrollTo(0,0)
}
function lessonView(){
 const q=db.lesson,sense=q.item.sense,spell=q.format==='spelling'
 const prompt=spell?'<p>'+esc(sense.part)+' '+esc(db.spellingMeaning)+'</p>'+(db.spellingPrompt?'<p id="spellPrompt" class="eng">'+esc(db.spellingPrompt)+'</p>':db.spellingGuide?'<p id="spellGuide">'+esc(db.spellingGuide)+'</p>':''):
   '<h1 class="word">'+esc(sense.term)+'</h1>'+(db.sound?'<small>/'+esc(db.sound)+'/</small>':'')+
   (db.focus?quote(db.focus):'<p class="eng">'+esc(db.example)+'</p>')
 let controls=''
 if(q.format==='introduction'||q.format==='recall'){
  if(!q.revealed)controls=btn('reveal','揭晓释义','primary')
  else controls='<h2 class="panel">'+esc(sense.part)+' '+esc(sense.meaning)+'</h2>'+row(q.format==='introduction'?
    btn('rate','不认识','','unknown')+btn('rate','模糊','','unsure')+btn('rate','认识','primary','known'):
    btn('miss','没想起')+btn('know','记得','primary'))
 }else{
  controls=spell?'<input id="spell" aria-label="输入拼写" placeholder="输入英文表达" autocomplete="off" spellcheck="false">'+btn('spell','提交拼写','primary'):
   db.options.map((s,i)=>btn('pick',s.part+'  '+s.meaning,'full',i)).join('')
  if(db.seen)controls+='<p class="panel">今天已揭晓过答案，本题不计独立答对。</p>'
  controls+=row((db.hint?'<p class="panel">提示 · '+esc(db.hint)+'</p>':btn('reveal','查看提示'))+btn('giveUp','不会，查看答案'))
 }
 $('page').innerHTML=heading(formats[q.format],db.label+(q.drill?'　/　自由加练':'　/　正式学习')+(db.batch?' · '+db.batch:''))+card(prompt+'<hr>'+controls)
 $('side').innerHTML=card('<h2>'+(q.drill?'自由加练':'自动保存学习进度')+'</h2><p>'+(q.drill?'保留已完成的首答。看过待答题的答案后，今天再答不计独立。':'退出后可接着上次的题。查看提示后答对会安排次日再练。')+'</p>'+btn('quiz','退出本轮'))
 if(!spell&&db.originDocument)sourceMedia(db.originDocument,false)
 if($('spell')){
   const input=$('spell'),submit=document.querySelector('button[data-a=spell]')
   input.oninput=()=>{submit.disabled=!input.value.trim()}
   input.oninput()
   input.onkeydown=e=>{if(e.key==='Enter'&&!e.isComposing&&!submit.disabled)run(()=>act(submit))}
 }
}
async function grade(data){
 const lesson=db.lesson
 await send('answer',{...data,lessonID:lesson.id})
 const result=db.result,drill=!!lesson.drill&&!db.returnToPlan,origin=db.reviewOrigin
 const retry=result.attempt&&(!result.success||result.attempt.detail?.hinted||result.attempt.detail?.answerSeen)
 const open=origin?'<details id="reviewOrigin"><summary>回看原文 · V'+origin.number+'</summary><h3>'+esc(origin.title)+'</h3>'+
  origin.lines.map((line,i)=>i===Number(origin.line)?quote(origin.parts):'<p class="eng">'+esc(line)+'</p>').join('')+'</details>':''
 const name=db.status==='独立答对'?'答对了':db.status
 $('page').innerHTML=heading(name,lesson.drill?'自由加练':'今日学习')+card('<h1 class="word">'+esc(db.term)+'</h1><p>'+esc(db.correct)+'</p>'+
  (result.picked&&!result.success?'<p>你的答案 · '+esc(result.picked)+'</p>':'')+
  '<p>'+(db.next?'下次复习 '+esc(db.next):'加练已记录，正式首答与日期不变。')+'</p>'+open+
  (retry?btn('retry','再练一次','full',lesson.format==='spelling'?'spelling':'weak'):'')+
  row(btn('quiz','返回复习')+(drill?(db.again?btn('practiceNext','下一项','primary',db.again):db.nextBatch?btn('nextBatch','继续下一批','primary',lesson.drill):''):(db.due?btn('begin','下一项','primary'):''))))
 $('side').innerHTML=card('<h2>今天的进度</h2><p>正式完成 '+db.agenda.today.length+' 项 · 加练 '+db.agenda.practiced+' 次</p>'+
   (db.agenda.weak?btn('practice','错词巩固','full','weak'):''))
 if(origin)sourceMedia(origin.document,false)
}
async function studyAction(a,k){
 switch(a){
 case 'quiz': await send('load');dashboard();break
 case 'configure':planForm();break
 case 'useBook':planForm({book:k,mode:db.plan?.mode==='personal'?'mixed':db.plan?.mode||'mixed'});break
 case 'planSave':{
   const plan={mode:$('mode').value,book:$('exam').value,limit:Number($('limit').value),preferred:Number($('preferred').value),pace:$('pace').value,spelling:$('style').value==='spell'}
   if(!Number.isInteger(plan.limit)||!Number.isInteger(plan.preferred))throw Error('请使用整数名额')
   await send('configure',{plan});dashboard();break
 }
 case 'disablePlan':await send('configure');dashboard();break
 case 'browse':await browse(db.plan?.book||'basic');break
 case 'lookup':case 'turn':await browse($('category').value,$('search').value,Number(k));break
 case 'pauseSaved':case 'resumeSaved':
   await send('pause',{choice:k,remembered:a==='pauseSaved'})
   book();break
 case 'pauseTerm':case 'resumeTerm':
   await send('pause',{choice:k,remembered:a==='pauseTerm'})
   await browse($('category').value,$('search').value,Number($('page').dataset.offset));break
 case 'tomorrow':await send('tomorrow');dashboard();break
 case 'retry':await send('practice',{kind:k,choice:db.result.attempt.senseID});lessonView();break
 case 'practice':case 'nextBatch':
   await send('practice',{kind:k,first:a==='nextBatch'?db.nextBatch:Number($('batch-'+k)?.value||0)});lessonView();break
 case 'begin':case 'reveal':case 'practiceNext':
   await send(a==='begin'?'review':a,{kind:k,lessonID:db.lesson?.id});lessonView();break
 case 'giveUp':await grade({kind:'giveUp'});break
 case 'rate':await grade({kind:k});break
 case 'miss':case 'know':await grade({remembered:a==='know'});break
 case 'pick':await grade({choice:db.options[Number(k)].id});break
 case 'spell':await grade({text:$('spell').value});break
 default:throw Error('操作未识别')
 }
}
