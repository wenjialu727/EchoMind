// All files remain on the local machine. Audio object URLs last for this page only.
const audioSources=new Map()
const demo='__DEMO_AUDIO__'
const fromBase64=value=>Uint8Array.from(atob(value),c=>c.charCodeAt(0))
let voiceFile=null
let pendingAudio=null, selectedPDF=null, speechToken=null
function resetImport(){
 if(pendingAudio)URL.revokeObjectURL(pendingAudio)
 pendingAudio=null
 voiceFile=null
 selectedPDF=null
 speechToken=null
}
function encodeFile(file){
 return new Promise((resolve,reject)=>{
   const reader=new FileReader()
   reader.onload=()=>resolve(reader.result.split(',')[1])
   reader.onerror=reject
   reader.readAsDataURL(file)
 })
}
function player(url,track,editable=false){
 const clip=track.segment
 return '<div class="listen"><audio id="sound" preload="auto" controls src="'+esc(url)+'"></audio>'+
 row(btn('rewind','退 5 秒')+btn('rateAudio','1×')+
 (clip?btn('abToggle','听全文'):'')+'<small id="loopInfo">'+(clip?'循环 '+clip.start.toFixed(1)+' – '+clip.end.toFixed(1)+' 秒':'原声 · '+track.duration.toFixed(1)+' 秒')+'</small>')+
 (editable?'<details id="ab"><summary>设置循环片段</summary>'+
 '<p>拖动进度条后标记，或直接输入秒数。所有版本和收藏共享本材料最近记住的片段。</p>'+
 '<div class="cut"><label>起点（秒）<input id="from" type="number" min="0" step="0.1" value="'+(clip?.start??0)+'"></label>'+
 '<label>终点（秒）<input id="until" type="number" min="0" step="0.1" value="'+(clip?.end??Math.floor(track.duration*10)/10)+'"></label></div>'+
 row(btn('markStart','设起点')+btn('markEnd','设终点')+btn('clip','记住片段','primary')+(clip?btn('clearClip','清除记录'):''))+'</details>':'')+'</div>'
}
function listen(track){
 const audio=$('sound')
 if(!audio||!track.segment)return
 const {start,end}=track.segment
 audio.dataset.loop='1'
 const update=()=>{
   if(audio.dataset.loop==='1'&&(audio.currentTime>=end||audio.currentTime<start-0.04))audio.currentTime=start
 }
 audio.onloadedmetadata=update
 audio.onplay=update
 audio.ontimeupdate=()=>{if(!audio.paused)update()}
 audio.onended=()=>{if(audio.dataset.loop==='1'){audio.currentTime=start;audio.play()}}
 if(audio.readyState)update()
}
function sourceMedia(documentID,editable){
 const media=db.media?.[documentID]
 if(!media)return
 const pdf=media.pdf?._0,track=media.audio?._0
 const node=document.createElement('article')
 if(pdf)node.innerHTML='<b>PDF · 第 '+pdf.first+'–'+pdf.last+' 页</b>　<small>共 '+pdf.count+' 页</small>'
 else if(track&&audioSources.has(documentID))node.innerHTML=player(audioSources.get(documentID),track,editable)
 else node.textContent='当前页面没有原声，仍可查看已保存的文字。'
 $('page').firstElementChild.after(node)
 if(track)listen(track)
}
async function importMedia(file,ext){
 if(file.size>20971520)throw Error('请选择 20 MB 以内的文件。')
 if(ext==='pdf'){
   const raw=await encodeFile(file)
   const data=await api('pdf',{raw})
   selectedPDF={raw,count:data.count}
   $('scan').innerHTML='<p>可复制文字的 PDF · 共 '+data.count+' 页</p><div class="cut"><label>起始页<input id="firstPage" type="number" min="1" value="1"></label>'+
    '<label>结束页<input id="lastPage" type="number" value="'+Math.min(12,data.count)+'"></label></div>'+
    row(btn('cancelPDF','取消')+btn('extract','提取英文','primary'))+'<small>每次最多 12 页，提取后请核对分栏和换行。</small>'
   return
 }
 $('status').textContent='在本机解码…'
 try{
   const raw=await encodeFile(file)
   const data=await api('audio',{kind:ext,raw})
   if($('body').value)throw Error('草稿已变化，保留了你的输入。')
   const wave=new Blob([fromBase64(data.wave)],{type:'audio/wav'})
   voiceFile=file
   pendingAudio=URL.createObjectURL(wave)
   draft={kind:'audio',raw:'',duration:data.duration}
   $('file').disabled=true
   $('side').innerHTML=card('<h2>听懂两个 bank</h2><p>① 点「转写英文」，对照原声校对。</p><p>② 保存后，展开「设置循环片段」选择起止位置。</p><p>③ 收藏原句中的词义，从复习页再听一次。</p><small>原声只在当前页面保留。试用结束会清除记录。</small>')
   document.querySelector('[data-a=fill]').hidden=true
   $('scan').innerHTML=player(pendingAudio,draft)+row('<small>本机 Whisper · 初稿请核对</small>'+btn('transcribe','转写英文','primary'))
   $('status').textContent='可以先试听、手工听写或生成英文初稿。'
 }catch(e){$('status').textContent='';$('file').value='';throw e}
}
function transcribe(){
 if($('body').value)throw Error('正文内已经有文字，请先核对草稿。')
 const token={},file=voiceFile,status=$('status')
 speechToken=token
 $('sound').pause()
 status.innerHTML='本机转写中… '+btn('stopSpeech','停止转写')
 encodeFile(file).then(raw=>api('transcribe',{kind:file.name.split('.').pop().toLowerCase(),raw})).then(r=>{
   if(speechToken!==token||!status.isConnected)return
   if($('body').value){status.textContent='正文已变化，保留你的输入。';return}
   draft.raw=r.text
   $('body').value=r.text
   document.querySelector('[data-a=transcribe]').hidden=true
   status.textContent='转写完成，请对照原声校对。清空正文仍会保留原声和 V1 初稿。'
 }).catch(error=>{if(speechToken===token&&status.isConnected)status.textContent=error.message})
 .finally(()=>{if(speechToken===token)speechToken=null})
}
async function mediaAction(a,k){
 const sound=$('sound')
 switch(a){
 case 'listenDemo':
   if(!demo||draft||$('body').value)throw Error('请先保存当前草稿，再新建材料。')
   await importMedia(new File([fromBase64(demo)],'flight.m4a',{type:'audio/mp4'}),'m4a')
   break
 case 'cancelPDF':$('file').value='';$('scan').innerHTML='';selectedPDF=null;break
 case 'extract':{
    const first=Number($('firstPage').value),last=Number($('lastPage').value)
    if(!Number.isInteger(first)||!Number.isInteger(last))throw Error('页码应为整数。')
    const {raw,count}=selectedPDF
    const data=await api('pdf',{raw,first,last})
    finishImport('pdf',data.text)
    Object.assign(draft,{first,last,count})
    break
 }
 case 'transcribe':if(!speechToken)transcribe();break
 case 'stopSpeech':speechToken=null;$('status').textContent='已停止接收转写，后台计算结束后可重试。';break
 case 'rewind':sound.currentTime=Math.max(0,sound.currentTime-5);break
 case 'rateAudio':{
    const rates=[1,1.25,1.5,0.75]
    sound.playbackRate=rates[(rates.indexOf(sound.playbackRate)+1)%rates.length]
    document.querySelector('[data-a=rateAudio]').textContent=sound.playbackRate+'×'
    break
 }
 case 'abToggle':{
    sound.dataset.loop=sound.dataset.loop==='1'?'0':'1'
    document.querySelector('[data-a=abToggle]').textContent=sound.dataset.loop==='1'?'听全文':'恢复循环'
    $('loopInfo').hidden=sound.dataset.loop!=='1'
    sound.currentTime=0
    if(sound.dataset.loop==='1')sound.onplay()
    break
 }
 case 'markStart':case 'markEnd':$(a==='markStart'?'from':'until').value=(Math.floor(sound.currentTime*10)/10).toFixed(1);break
 case 'clip':case 'clearClip':{
    const start=Number($('from').value),end=Number($('until').value)
    if(a==='clip'&&(!Number.isFinite(start)||!Number.isFinite(end)))throw Error('请输入片段起止秒数。')
    await send('segment',a==='clip'?{start,end}:{})
    read()
    $('notice').textContent=a==='clip'?'已保存。回看原文或复习时可以重听这段。':'已清除片段记录。'
    break
 }
 default: return studyAction(a,k)
 }
}
