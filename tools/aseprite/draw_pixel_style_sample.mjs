// Run from the project root with node. All pixels are painted by aseprite-ai-artist.
import { mkdir, writeFile } from 'node:fs/promises';
import { resolve, join } from 'node:path';
import { pathToFileURL } from 'node:url';
import assert from 'node:assert/strict';

const root = process.cwd();
const pkg = process.env.ASEPRITE_ARTIST_ROOT || join(process.env.APPDATA, 'npm/node_modules/@pebbly/aseprite-ai-artist');
const { HeadlessClient } = await import(pathToFileURL(join(pkg, 'dist/bridge/headless.js')));
const { compileGrid } = await import(pathToFileURL(join(pkg, 'dist/lib/grid.js')));
const sources = resolve('tools/aseprite_sources/pixel_direction');
const previews = resolve('previews/pixel_direction');
await mkdir(sources, { recursive: true });
await mkdir(previews, { recursive: true });

const ink = '#151c20';
const palette = {
  O: ink, H: '#202325', h: '#34383a', S: '#b98165', s: '#8e594b',
  L: '#dbac83', E: '#ede0b1', J: '#364237', j: '#27332f',
  K: '#50604b', k: '#68735b', T: '#202b29', B: '#493c32',
  b: '#65513c', P: '#2d343b', p: '#414952', Q: '#61696b',
};
// Hand-authored 18 x 36 logical pixels. The 64 x 88 export uses crisp 2x pixels.
const front = [
  '......OOOOOO......',
  '.....OHHHHHHO.....',
  '....OHHHhhHHHO....',
  '....OHHhhhhHHO....',
  '....OHHHhHHHHO....',
  '....OHSLHLHSHO....',
  '....OSLELLELSO....',
  '.....SLOLL0LS.....',
  '.....SLLLLLLS.....',
  '......SLLLSS......',
  '......OSSSO.......',
  '....OOjSSjOO......',
  '...OJKKTTJJjO.....',
  '..OjJKKTTJJjjO....',
  '..OjJKbTTJJjjO....',
  '..OjJKbTTJJjJO....',
  '..OjJKbTTJJjJO....',
  '..OjJKbTTJJjJO....',
  '..OjJJbTTJJjJO....',
  '..OjJJbTTJJjJO....',
  '..OjJJbTTJJjJO....',
  '..OjJKKTTJJjJO....',
  '..OSJKKTTJJjSO....',
  '..OSJKKTTJJjSO....',
  '...OOjJBBJjOO.....',
  '.....OPPpPO.......',
  '.....OPPpPO.......',
  '.....OPPOPO.......',
  '.....OpPOPO.......',
  '.....OpPOPO.......',
  '.....OpPOPO.......',
  '.....OpPOPO.......',
  '.....OPPOPO.......',
  '....OQPOOQPO......',
  '....OQPOOQPO......',
  '....OOOOOOOO......',
].map(row => row.replaceAll('0', 'O'));

const back = [
  '......OOOOOO......',
  '.....OHHHHHHO.....',
  '....OHhhhhHHHO....',
  '....OHhhhhHHHO....',
  '....OHHhhhhHHO....',
  '....OHHHHHHHHO....',
  '....OHHHHHHHHO....',
  '.....OHHHHHHO.....',
  '.....OSHHHHSO.....',
  '......OSSSSO......',
  '......OjJjO.......',
  '....OOjJJjOO......',
  '...OjKJJJJJjO.....',
  '..OjJKbJJbJjjO....',
  '..OjJKbJJbJjjO....',
  '..OjJBBBBBJjJO....',
  '..OjJBbbbBJjJO....',
  '..OjJBbbbBJjJO....',
  '..OjJBbbbBJjJO....',
  '..OjJBbbbBJjJO....',
  '..OjJBBbBBJjJO....',
  '..OjJJJJJJJjJO....',
  '..OSJKKJJJJjSO....',
  '..OSJKKJJJJjSO....',
  '...OOjJJJJjOO.....',
  '.....OPPpPO.......',
  '.....OPPpPO.......',
  '.....OPPOPO.......',
  '.....OpPOPO.......',
  '.....OpPOPO.......',
  '.....OpPOPO.......',
  '.....OpPOPO.......',
  '.....OPPOPO.......',
  '....OQPOOQPO......',
  '....OQPOOQPO......',
  '....OOOOOOOO......',
];

const side = [
  '......OOOOOO......',
  '.....OHHHHHHO.....',
  '....OHHHhhHHHO....',
  '....OHHhhhHHHO....',
  '....OHHHHHLSHO....',
  '....OHHHHLLLSO....',
  '....OHHHSLOLSO....',
  '.....OHSSLLLLSO...',
  '.....OHSSLLLSO....',
  '......OSSSSSO.....',
  '......OjSSO.......',
  '.....OjJJjjO......',
  '....OBjKKJJjO.....',
  '....OBjKKJJjO.....',
  '....OBjKJJJjO.....',
  '....OBjKJJJjO.....',
  '....OBjKJJJjO.....',
  '....OBjKJJJjO.....',
  '....OBjKJJJjO.....',
  '....OBjJJJJjO.....',
  '....OBjJJJJjO.....',
  '.....OjJJJJjO.....',
  '.....OjJSSJjO.....',
  '.....OjJSSJjO.....',
  '.....OOJJJJOO.....',
  '......OPPpPO......',
  '......OPPpPO......',
  '......OPPpPO......',
  '......OPPpPO......',
  '......OPPpPO......',
  '......OPPpPO......',
  '......OPPpPO......',
  '......OPPpPO......',
  '......OPPQQPO.....',
  '......OPPQQPO.....',
  '......OOOOOOO.....',
];
for (const rows of [front, back, side]) {
  assert.equal(rows.length, 36);
  rows.forEach((row, i) => assert.equal(row.length, 18, `row ${i}: ${row}`));
}
const purple = { ...palette, J:'#493953', j:'#302c40', K:'#675071', k:'#8b6b8c', H:'#252c34', h:'#414b57' };
const zombie = { ...palette, S:'#788370', s:'#596653', L:'#a0a487', E:'#d6c68b', J:'#514139', j:'#342f2c', K:'#6b5744' };
const survivorPalettes = [palette,
  {...palette,J:'#3c5061',j:'#2b3846',K:'#627789'},
  {...palette,J:'#80513d',j:'#4e3830',K:'#a47752'},
  purple,
  {...palette,J:'#426159',j:'#293f3c',K:'#6c8671'},
  {...palette,J:'#8a8165',j:'#514e43',K:'#b1a080'},
];
const zombiePalettes = [zombie,
  {...zombie,J:'#3b4d59',j:'#29363d',K:'#5c6b72',L:'#99a38d'},
  {...zombie,J:'#63505d',j:'#3e333e',K:'#806773',L:'#b2aa83'},
].map(p=>({...p,R:'#78473e'}));
const colors = [...new Set([...survivorPalettes.flatMap(Object.values), ...zombiePalettes.flatMap(Object.values),
  '#252f32','#303c3c','#394747','#485350','#60665b','#798072','#959782',
  '#aca58b','#c6b99a','#696b5b','#4c5146','#8c6a51','#6b4c41',
  '#49393a','#a67a57','#ba9164','#d4b37a','#657b7a','#405b60',
  '#293d43','#9bb0a0','#747c6b','#1e292b','#52614b','#728056',
  '#3c493b','#9b6847','#bd8961','#c1aa77','#4b5c52','#35433e',
])];
const client = new HeadlessClient({ asepritePath: resolve('tools/aseprite/aseprite.exe'), root: pkg, cwd: root });
const report = [];
function rect(x,y,w,h,c) { return { kind:'rect', rect:{x,y,width:w,height:h}, color:c, fill:c }; }
function line(x,y,x2,y2,c) { return { kind:'line', from:{x:Math.round(x),y:Math.round(y)}, to:{x:Math.round(x2),y:Math.round(y2)}, color:c, thickness:1 }; }
function poly(points,c,outline=c) { return { kind:'polyline', points:points.map(([x,y])=>({x:Math.round(x),y:Math.round(y)})), closed:true, color:outline, fill:c }; }
function grid(rows,p,x,y,scale=1) {
  const large=rows.flatMap(row=>Array(scale).fill([...row].map(c=>c.repeat(scale)).join('')));
  return compileGrid({x,y,rows:large,legend:p,transparent:'skip'}, {width:512,height:320}).ops;
}
async function create(width,height) {
  const d=await client.call('sprite.manage',{op:'new',width,height,colorMode:'rgb'});
  const id='#'+d.id;
  await client.call('palette.set',{sprite:id, colors, append:false});
  const info=await client.call('sprite.info',{sprite:id,includePalette:false});
  return { id, layer:info.layers[0].name };
}
async function paint(d,ops,label) {
  console.log(label);
  const r=await client.call('draw.batch',{sprite:d.id,layer:d.layer,frame:d.frame||1,ops,paletteLock:true,label});
  assert(!(r.snapped||[]).length,'Unexpected palette snapping');
}
async function save(d,name,scale=1) {
  await client.call('sprite.manage',{op:'save_as',sprite:d.id,path:join(sources,name+'.aseprite')});
  await client.call('export.run',{op:'png',sprite:d.id,path:join(previews,name+'.png'),frame:1,scale});
  const result=await client.call('validate.run',{sprite:d.id,checks:['layers','export_readiness']});
  report.push({name,...result});
  assert(Array.isArray(result.findings), 'Missing validation findings');
  assert(!result.findings.some(f => f.severity === 'error'), JSON.stringify(result.findings));
}

function walkingRows(rows,phase,direction,isZombie) {
  const out=rows.map(row=>[...row]);
  // Two contact poses: distinct bent knees and opposite planted feet, fixed body pivot.
  const legs = phase===0 ? [
    '.....OPPpPO.......','.....OPPpPO.......','....OpPPOPO.......',
    '....OpPOOPO.......','...OpPO.OPO.......','...OpPO.OPO.......',
    '...OpPO.OPPO......','...OPPO..OPO......','...OQPO..OPO......',
    '...OOOO..OQPO.....','.........OOOO.....',
  ] : [
    '.....OPPpPO.......','.....OPPpPO.......','.....OPPOpPO......',
    '.....OPOOOpPO.....','.....OPO..OpPO....','.....OPO..OpPO....',
    '....OPPO..OpPO....','....OPO...OPPO....','....OPO...OQPO....',
    '...OQPO...OOOO....','...OOOO...........',
  ];
  if(direction==='side') {
    for(let y=0;y<legs.length;y++) {
      // Near and far legs have different values so sideways motion stays readable.
      legs[y]=legs[y].replaceAll('p','Q');
    }
  }
  legs.forEach((row,i)=>{ assert.equal(row.length,18); out[25+i]=[...row]; });
  // Swing the lower arms only; shoulders and torso stay attached.
  for(const [x0,x1,dy] of [[2,3,phase===0?-1:1],[12,13,phase===0?1:-1]]) {
    if(direction==='side') continue;
    for(let y=18;y<=24;y++) for(let x=x0;x<=x1;x++) out[y][x]='.';
    for(let y=18;y<=23;y++) for(let x=x0;x<=x1;x++) {
      if(rows[y][x]!=='.') out[y+dy][x]=rows[y][x];
    }
  }
  if(isZombie) {
    out[18][8]='R'; out[19][8]='R'; out[20][7]='R';
    out[23][5]='.'; out[24][6]='.';
  }
  return out.map(row=>row.join(''));
}

async function exportRuntimeActors() {
  const output=resolve('assets/pixel/actors');
  const runtimeSources=join(sources,'runtime');
  await mkdir(runtimeSources,{recursive:true});
  const actorFiles=[];
  for(const isZombie of [false,true]) {
    const variants=isZombie?zombiePalettes:survivorPalettes;
    for(let variant=0;variant<variants.length;variant++) {
      const d=await create(64,88);
      const count=isZombie?6:9;
      await client.call('frame.apply',{sprite:d.id,op:'add',count:count-1});
      await client.call('frame.apply',{sprite:d.id,op:'set_duration',durations:Array(count).fill(isZombie?200:125)});
      let frame=0;
      for(const [direction,base] of [['front',front],['back',back],['side',side]]) {
        const states=isZombie?[0,1]:[-1,0,1];
        const first=frame+1;
        for(const phase of states) {
          d.frame=++frame;
          const rows=phase<0?base:walkingRows(base,phase,direction,isZombie);
          assert(phase<0 || rows.join('')!==base.join(''),'Walking pose must differ from idle');
          const state=phase<0?'idle':`walk_${phase}`;
          const name=isZombie?`zombie_${variant}_${direction}_${phase}.png`:`player_v${variant}_${direction}_${state}.png`;
          await paint(d,grid(rows,variants[variant],14,8,2),name);
          await client.call('export.run',{op:'png',sprite:d.id,path:join(output,name),frame:d.frame,scale:1});
          actorFiles.push(name);
          if(!isZombie && variant===0) {
            const fallback=`player_${direction}_${state}.png`;
            await client.call('export.run',{op:'png',sprite:d.id,path:join(output,fallback),frame:d.frame,scale:1});
            actorFiles.push(fallback);
          }
        }
        if(!isZombie) await client.call('tag.apply',{op:'create',sprite:d.id,name:direction+'_idle',from:first,to:first});
        await client.call('tag.apply',{op:'create',sprite:d.id,name:direction+'_walk',from:first+(isZombie?0:1),to:frame,direction:'forward'});
      }
      const name=`${isZombie?'zombies':'survivors'}_pixel_v${variant}`;
      await client.call('sprite.manage',{op:'save_as',sprite:d.id,path:join(runtimeSources,name+'.aseprite')});
      const validation=await client.call('validate.run',{sprite:d.id,checks:['layers','animation','export_readiness']});
      assert(!validation.findings.some(f=>f.severity==='error'),JSON.stringify(validation));
      report.push({name,...validation});
      // Export a contact sheet through Aseprite itself for visual inspection of each pose.
      if(variant===0) {
        await client.call('export.run',{op:'spritesheet',sprite:d.id,path:join(previews,name+'_sheet.png'),sheetType:'horizontal',scale:2,includeJson:true});
      }
    }
  }
  assert.equal(new Set(actorFiles).size,81);
  await writeFile(join(previews,'runtime-validation.json'),JSON.stringify({tool:'@pebbly/aseprite-ai-artist',version:'0.8.3',actorFiles,reports:report},null,2));
  console.log('PASS: 81 runtime sprites, 9 editable sources, fixed 64x88 canvas and foot baseline y=80');
}

try {
  assert(await client.waitForBridge(15000),'Aseprite bridge unavailable');
  await client.call('session.site',{});
  if(process.argv.includes('--export-actors')) {
    await exportRuntimeActors();
  } else {
  for (const [name,rows] of [['front',front],['back',back],['side',side]]) {
    const d=await create(64,88);
    await paint(d,grid(rows,palette,14,8,2),'Draw pixel survivor '+name);
    await save(d,'survivor_'+name);
  }
  const sheet=await create(256,72);
  await paint(sheet,[rect(0,0,256,72,'#252f32'),rect(0,56,256,1,'#485350'),
    ...grid(front,palette,15,16),...grid(back,palette,56,16),...grid(side,palette,97,16),
    ...grid(front,purple,138,16),...grid(back,purple,179,16),...grid(front,zombie,220,16)],'Pixel survivor direction and palette lineup');
  await save(sheet,'survivor_lineup',4);

  const scene=await create(384,240);
  await paint(scene,[rect(0,0,384,240,'#252f32')],'Background');
  const ground=[];
  // 2:1 pavement grid; each colour is a deliberate cluster, not texture noise.
  for(let y=-32;y<240;y+=16) for(let x=-48;x<384;x+=32) {
    ground.push(poly([[x,y],[x+16,y-8],[x+32,y],[x+16,y+8]], '#303c3c','#252f32'));
  }
  ground.push(poly([[59,116],[163,64],[300,132],[196,184]],'#1e292b'));
  ground.push(poly([[60,115],[160,65],[276,123],[176,173]],'#60665b',ink));
  await paint(scene,ground,'Dimetric street and foundation');
  await client.call('layer.apply',{op:'create',sprite:scene.id,name:'House - plaster and openings'});
  scene.layer='House - plaster and openings';
  const face=(u,v,w,h,c,dark=false,edge=c)=>{
    const p=(x,y)=>dark?[176+x,121-x/2+y]:[64+x,65+x/2+y];
    return poly([p(u,v),p(u+w,v),p(u+w,v+h),p(u,v+h)],c,edge);
  };
  const house=[
    poly([[176,121],[224,64],[272,73]],'#696b5b',ink),
    face(0,0,112,50,'#959782',false,ink),face(0,0,96,50,'#696b5b',true,ink),
    face(0,43,112,7,'#60665b'),face(0,43,96,7,'#4c5146',true),
    line(65,67,65,114,'#c6b99a'),line(175,122,175,169,'#aca58b'),
    // Front door fits a standing character, with a dark reveal and doorstep.
    face(64,13,19,37,'#c6b99a',false,ink),face(66,16,15,34,'#6b4c41',false,ink),
    face(69,17,1,31,'#8c6a51'),face(75,17,1,31,'#8c6a51'),
    face(77,31,2,2,'#d4b37a'),
    poly([[126,146],[149,157],[144,160],[121,149]],'#aca58b',ink),
    face(16,12,24,23,'#c6b99a',false,ink),face(19,15,18,17,'#293d43'),
    face(27,15,2,17,'#657b7a'),face(19,23,18,1,'#657b7a'),
    face(20,16,4,1,'#9bb0a0'),face(15,35,26,2,'#aca58b',false,ink),
    face(28,12,26,24,'#798072',true,ink),face(31,15,20,18,'#293d43',true),
    face(40,15,2,18,'#657b7a',true),face(31,23,20,1,'#405b60',true),
    face(32,16,5,1,'#9bb0a0',true),face(27,36,28,2,'#798072',true,ink),
    face(72,14,17,22,ink,true),face(70,18,21,4,'#8c6a51',true,'#49393a'),
    face(71,28,20,4,'#a67a57',true,'#49393a'),
    face(73,19,1,1,'#d4b37a',true),face(88,29,1,1,'#d4b37a',true),
    // Exposed brick and cracks are placed in a few deliberate clusters.
    face(3,39,17,6,'#8c6a51'),face(4,42,14,1,'#6b4c41'),face(10,39,1,3,'#6b4c41'),
    face(59,40,14,7,'#6b4c41',true),face(60,43,12,1,'#a67a57',true),
    line(114,99,112,105,'#60665b'),line(112,105,115,110,'#60665b'),
    poly([[219,86],[229,81],[229,88],[219,93]],ink),
    line(221,87,227,84,'#4c5146'),line(221,90,227,87,'#4c5146'),
  ];
  await paint(scene,house,'Connected thin walls, door, window reveals and wear');
  await client.call('layer.apply',{op:'create',sprite:scene.id,name:'House - sloped tile roof'});
  scene.layer='House - sloped tile roof';
  const roof=[
    // Ridge runs down the long axis; eaves stay on exact dimetric steps.
    poly([[112,8],[162,14],[276,71],[224,64]],'#6b4c41',ink),
    poly([[112,8],[224,64],[176,123],[60,65]],'#8c6a51',ink),
  ];
  // Courses follow the same slope between the ridge and front eave.
  for(let r=1;r<8;r++) {
    const t=r/8;
    const ax=Math.round(112-52*t), ay=Math.round(8+57*t);
    const bx=Math.round(224-48*t), by=Math.round(64+59*t);
    roof.push(line(ax,ay,bx,by,'#6b4c41'),line(ax,ay-1,bx,by-1,'#a67a57'));
    for(let k=0;k<10;k++) {
      const u=(k+(r%2)*0.5)/10;
      if(u>=1) continue;
      const px=Math.round(ax+(bx-ax)*u),py=Math.round(ay+(by-ay)*u);
      roof.push(line(px,py,px-5,py+6,'#6b4c41'));
    }
  }
  roof.push(line(112,7,224,63,'#ba9164'),line(60,66,176,124,ink),line(60,68,176,126,'#49393a'));
  // A small broken patch, not randomly distributed speckles.
  roof.push(poly([[127,62],[139,68],[132,76],[120,70]],'#49393a'),line(122,69,129,73,'#6b4c41'));
  await paint(scene,roof,'Hand-pixelled roof courses');

  await client.call('layer.apply',{op:'create',sprite:scene.id,name:'Survivors and street props'});
  scene.layer='Survivors and street props';
  const props=[
    // Crate, survival supply bag, grass growing through the pavement.
    poly([[275,173],[287,167],[300,173],[287,180]],'#a67a57',ink),
    poly([[275,173],[287,180],[287,194],[275,187]],'#8c6a51',ink),
    poly([[287,180],[300,173],[300,187],[287,194]],'#6b4c41',ink),
    line(279,178,279,187,'#ba9164'),line(292,180,292,188,'#8c6a51'),
    line(279,184,285,188,'#6b4c41'),
    rect(247,190,10,6,'#3c493b'),rect(249,188,6,2,'#728056'),
    line(54,173,51,166,'#52614b'),line(54,173,56,166,'#728056'),
    line(314,193,311,185,'#52614b'),line(314,193,317,186,'#728056'),
    line(45,109,43,102,'#52614b'),line(45,109,48,104,'#728056'),
    line(184,223,182,218,'#52614b'),line(184,223,188,216,'#728056'),
    {kind:'ellipse',rect:{x:100,y:179,width:22,height:7},color:'#1e292b',fill:'#1e292b'},
    ...grid(front,palette,102,147),
    {kind:'ellipse',rect:{x:157,y:201,width:22,height:7},color:'#1e292b',fill:'#1e292b'},
    ...grid(back,purple,159,169),
    ...grid(side,palette,301,116),
  ];
  await paint(scene,props,'Survivors at native pixel scale');
  await save(scene,'street_house_sample',3);
  await writeFile(join(previews,'validation.json'),JSON.stringify({tool:'@pebbly/aseprite-ai-artist',version:'0.8.3',reports:report},null,2));
  console.log(JSON.stringify({previews,source:sources,validated:report.length}));
  }
} finally { client.close(); }
