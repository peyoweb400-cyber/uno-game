const express = require('express');
const http = require('http');
const { Server } = require('socket.io');
const app = express();
const server = http.createServer(app);
const io = new Server(server);
app.use(express.static('public'));

const rooms = {};

function shuffle(a) { for(let i=a.length-1; i>0; i--) { const j = Math.floor(Math.random()*(i+1)); [a[i],a[j]]=[a[j],a[i]]; } }

function createDeck() {
  const c=['red','blue','green','yellow']; let d=[];
  for(let x of c){
    d.push({color:x,value:'0'}); for(let i=1;i<=9;i++){d.push({color:x,value:String(i)});d.push({color:x,value:String(i)});}
    for(let i=0;i<2;i++){d.push({color:x,value:'skip'});d.push({color:x,value:'reverse'});d.push({color:x,value:'+2'});}
  }
  for(let i=0;i<4;i++){d.push({color:'wild',value:'wild'});d.push({color:'wild',value:'+4'});}
  shuffle(d); return d;
}

function nxt(r){let n=r.cur+r.dir;if(n>=r.pl.length)n=0;if(n<0)n=r.pl.length-1;return n;}

function applyCard(card,room){
  if(card.value==='skip')room.cur=nxt(room);
  else if(card.value==='reverse'){room.dir*=-1;if(room.pl.length===2)room.cur=nxt(room);}
  else if(card.value==='+2'){let t=nxt(room);for(let i=0;i<2;i++)room.pl[t].hand.push(room.deck.pop());room.cur=t;}
  else if(card.value==='+4'){let t=nxt(room);for(let i=0;i<4;i++)room.pl[t].hand.push(room.deck.pop());room.cur=t;}
}

function broadcast(rid){
  let room=rooms[rid];if(!room)return;
  let top=room.discard[room.discard.length-1];
  for(let p of room.pl){
    io.to(p.id).emit('gameState',{
      players:room.pl.map(x=>({id:x.id,name:x.name,cardCount:x.hand.length})),
      currentPlayer:room.pl[room.cur]?.id, topCard:top, winner:room.winner,
      hand:p.hand, awaitingColor:room.awaitingColor
    });
  }
}

function start(rid){
  let room=rooms[rid];
  room.deck=createDeck(); room.discard=[]; room.winner=null; room.dir=1; room.awaitingColor=null;
  for(let p of room.pl)p.hand=[];
  for(let i=0;i<7;i++)for(let p of room.pl)p.hand.push(room.deck.pop());
  let first=room.deck.pop();
  while(first.value==='wild'||first.value==='+4'){room.deck.unshift(first);shuffle(room.deck);first=room.deck.pop();}
  room.discard.push(first); applyCard(first,room); room.cur=0; broadcast(rid);
}

io.on('connection',socket=>{
  socket.on('createRoom',name=>{
    let rid=Math.random().toString(36).substring(2,7).toUpperCase();
    rooms[rid]={pl:[{id:socket.id,name,hand:[]}],deck:[],discard:[],cur:0,dir:1,winner:null,awaitingColor:null};
    socket.join(rid); socket.emit('roomCreated',rid);
  });
  socket.on('joinRoom',({roomId,playerName})=>{
    let room=rooms[roomId];
    if(!room)return socket.emit('error','اتاق پیدا نشد');
    room.pl.push({id:socket.id,name:playerName,hand:[]});
    socket.join(roomId);
    if(room.pl.length>=2)start(roomId);else broadcast(roomId);
  });
  socket.on('playCard',({roomId,cardIndex,chosenColor})=>{
    let room=rooms[roomId];if(!room||room.winner)return;
    if(room.awaitingColor&&chosenColor){room.discard[room.discard.length-1].chosenColor=chosenColor;room.awaitingColor=null;room.cur=nxt(room);broadcast(roomId);return;}
    if(room.pl[room.cur].id!==socket.id)return;
    let player=room.pl.find(p=>p.id===socket.id);
    let card=player.hand[cardIndex],top=room.discard[room.discard.length-1],vc=top.chosenColor||top.color;
    if(card.color!=='wild'&&card.color!==vc&&card.value!==top.value)return;
    player.hand.splice(cardIndex,1);room.discard.push(card);
    if(card.color==='wild'){room.awaitingColor=socket.id;if(card.value==='+4')applyCard(card,room);}
    else{applyCard(card,room);if(card.value!=='skip'&&card.value!=='reverse'&&card.value!=='+2')room.cur=nxt(room);}
    if(player.hand.length===0)room.winner=socket.id;
    broadcast(roomId);
  });
  socket.on('drawCard',rid=>{
    let room=rooms[rid];if(!room||room.winner||room.awaitingColor||room.pl[room.cur].id!==socket.id)return;
    let player=room.pl.find(p=>p.id===socket.id);player.hand.push(room.deck.pop());
    room.cur=nxt(room);broadcast(rid);
  });
  socket.on('chat',({roomId,text})=>{
    let room=rooms[roomId];if(!room)return;
    let player=room.pl.find(p=>p.id===socket.id);
    io.to(roomId).emit('chatMessage',{from:player?player.name:'?',text});
  });
  socket.on('disconnect',()=>{
    for(let id in rooms){rooms[id].pl=rooms[id].pl.filter(p=>p.id!==socket.id);if(rooms[id].pl.length===0)delete rooms[id];else broadcast(id);}
  });
});

server.listen(3000,()=>console.log('Server running on port 3000'));
