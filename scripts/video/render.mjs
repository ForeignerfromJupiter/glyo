// Draws a video frame by frame in headless Chromium and encodes it. Usage:
//   node render.mjs intro|short OUT.mp4 WORK_DIR [VOICE] [stills t1,t2,...]
import {createRequire} from "node:module"; import {spawn} from "node:child_process"; import fs from "node:fs"; import path from "node:path"; import {pathToFileURL,fileURLToPath} from "node:url";
const {chromium}=createRequire(process.env.PLAYWRIGHT+"/")("playwright");
const [,,v,out,work,voice,stills]=process.argv,here=path.dirname(fileURLToPath(import.meta.url)),tall=v==="short",size=tall?{width:1080,height:1920}:{width:1920,height:1080},FPS=30;
const u=pathToFileURL(path.join(here,"video.html"));u.searchParams.set("v",v);u.searchParams.set("frames",pathToFileURL(path.join(work,"frames")).href);u.searchParams.set("img",pathToFileURL(path.join(here,"../../site/img")).href);
if(!tall)u.searchParams.set("caps",fs.readFileSync(path.join(work,"captions.json"),"utf8"));
const dir=path.join(work,v+(stills?"-stills":"-out"));fs.rmSync(dir,{recursive:true,force:true});fs.mkdirSync(dir,{recursive:true});
const times=stills?stills.split(",").map(Number):Array.from({length:(tall?25:92)*FPS},(_,i)=>i/FPS),W=stills?1:+(process.env.WORKERS||6);let missing=0;
await Promise.all(Array.from({length:W},async(_,w)=>{const b=await chromium.launch({executablePath:process.env.CHROME||undefined,args:["--allow-file-access-from-files"]}),p=await b.newPage({viewport:size});p.on("pageerror",e=>{console.error(String(e));process.exitCode=1});
  await p.goto(u.href);for(let i=w;i<times.length;i+=W){await p.evaluate(t=>render(t),times[i]);await p.screenshot({path:`${dir}/${String(i+1).padStart(5,"0")}.jpg`,type:"jpeg",quality:93})}
  missing+=await p.evaluate(()=>window.missing||0);await b.close()}));
console.log(v,times.length,"frames, missing images:",missing);
if(!stills)await new Promise((ok,no)=>{const a=["-v","error","-y","-framerate",String(FPS),"-i",`${dir}/%05d.jpg`];if(voice&&voice!=="-")a.push("-i",voice,"-c:a","aac","-b:a","192k","-shortest");
  a.push("-c:v","libx264","-preset","medium","-crf","19","-pix_fmt","yuv420p","-movflags","+faststart",out);spawn("ffmpeg",a,{stdio:"inherit"}).on("exit",c=>c?no(Error("ffmpeg "+c)):ok())});
