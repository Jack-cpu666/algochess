#include <bits/stdc++.h>
using namespace std;
using Clock=chrono::steady_clock;
string types=".pnbrqk";
string sq(int i){return string(1,'a'+i%16)+char('1'+i/16);}
int idx(string s){return s[0]-97+16*(s[1]-49);}
struct Move{
 int a,b,p=0,order=0;
 string name()const{return sq(a)+sq(b)+(p?types.substr(p,1):"");}
};
int dirs[]={1,-1,16,-16,15,-15,17,-17,14,-14,18,-18,31,-31,33,-33};
int val[]={0,100,320,335,510,940,20000};
struct Board{
 signed char x[128]={};
 int s=1,rights=0,ep=-1,half=0;
 Board(string fen){
  istringstream in(fen);string a,b,c,d;in>>a>>b>>c>>d>>half;
  int i=112;for(char t:a)if(t=='/')i-=24;else if(isdigit(t))i+=t-48;else x[i++]=(isupper(t)?1:-1)*int(types.find(tolower(t)));
  s=b=="w"?1:-1;for(char t:c)if(t!='-')rights|=1<<string("KQkq").find(t);
  if(d!="-")ep=idx(d);
 }
 bool attacked(int k,int side)const{
  for(int i=0;i<16;i++){
   int d=dirs[i];
   for(int j=k+d;!(j&136);j+=d){
    int t=-side*x[j];
    if(t){
     if(i>=8){if(t==2)return true;}
     else if(t==5||t==(i<4?4:3)||(j==k+d&&(t==6||(t==1&&abs(d-side*16)==1))))return true;
     break;
    }
    if(i>=8)break;
   }
  }return false;
 }
 bool check(int side)const{return attacked(find(x,x+128,6*side)-x,side);}
 Board play(Move m)const{
  Board y=*this;int a=m.a,b=m.b,t=s*x[a];
  y.half=t==1||x[b]?0:half+1;y.ep=-1;
  if(t==1){if(b==ep)y.x[b-s*16]=0;if(abs(a-b)==32)y.ep=(a+b)/2;}
  if(t==6){
   y.rights&=s==1?12:3;
   if(abs(a-b)==2){y.x[b>a?a+3:a-4]=0;y.x[(a+b)/2]=4*s;}
  }
  int corners[]={7,0,119,112};
  for(int i=0;i<4;i++)if(a==corners[i]||b==corners[i])y.rights&=~(1<<i);
  y.x[a]=0;y.x[b]=m.p?s*m.p:x[a];y.s=-s;return y;
 }
 vector<Move> moves()const{
  vector<Move> v;v.reserve(48);
  for(int a=0;a<120;a++){
   int t=x[a]*s;if(t<=0)continue;
   auto add=[&](int b,int p=0){
    Move m{a,b,p,16*val[abs(x[b])]+val[p]-val[t]};
    if(!play(m).check(s))v.push_back(m);
   };
   if(t==1){
    int h=a+16*s;
    for(int d:{0,-1,1}){
     int b=h+d;if(b&136)continue;
     if(d?(x[b]*s<0||b==ep):!x[b]){
      if(b<8||b>=112)for(int p=2;p<=5;p++)add(b,p);
      else add(b);
      if(!d&&a/16==(s==1?1:6)&&!x[b+s*16])add(b+s*16);
     }
    }
   }else{
    for(int i=t==2?8:t==3?4:0;i<(t==2?16:t==4?4:8);i++){
     int d=dirs[i];
     for(int b=a+d;!(b&136)&&s*x[b]<=0;b+=d){
      add(b);if(x[b]||t==2||t==6)break;
     }
    }
    if(t==6&&rights&&!check(s)){
     int r=rights>>(s==1?0:2);
     if((r&1)&&!x[a+1]&&!x[a+2]&&!attacked(a+1,s))add(a+2);
     if((r&2)&&!x[a-1]&&!x[a-2]&&!x[a-3]&&!attacked(a-1,s))add(a-2);
    }
   }
  }return v;
 }
 string key()const{
  string k((char*)x,120);k+=char(s);k+=char(rights);
  if(ep>=0)for(auto m:moves())if(m.b==ep&&abs(x[m.a])==1){k+=char(ep);break;}
  return k;
 }
 bool dead()const{
  int n=0,colors=0,knights=0;
  for(int i=0;i<120;i++)if(x[i]&&abs(x[i])!=6){
   int t=abs(x[i]);if(t!=2&&t!=3)return false;
   n++;knights+=t==2;colors|=1<<((i+i/16)&1);
  }return n<=1||(!knights&&colors!=3);
 }
 int eval()const{
  int score=0,phase=0,kings=0,bish[2]={},pawns[2][10]={};
  for(int a=0;a<120;a++)if(x[a]&&abs(x[a])!=6)phase+=val[abs(x[a])];
  int middle=min(256,phase*256/7800);
  for(int i=0;i<120;i++)if(x[i]){
   int w=x[i]>0,c=w?1:-1,t=abs(x[i]),f=i%16,r=w?i/16:7-i/16;
   int center=14-abs(2*f-7)-abs(2*r-7),bonus=0;
   if(t==1){bonus=(f>=2&&f<=5?center*2:0)+r*3;
    bool passed=true;
    for(int j=i+16*c;!(j&136);j+=16*c)for(int d=-1;d<=1;d++)
     if(!((j+d)&136)&&x[j+d]==-c)passed=false;
    if(passed)bonus+=r*r*(512-middle)/128;
    if(f<=1||f>=6)bonus-=r*r*middle/128;pawns[w][f+1]++;}
   if(t==2)bonus=5*center;
   if(t==5&&r>1)bonus-=15;
   if(t==3){bonus=3*center;bish[w]++;}
   if(t==4){
    bonus=r==6?24:0;
    bool own=false,enemy=false;
    for(int j=f;j<120;j+=16){own|=x[j]==c;enemy|=x[j]==-c;}
    if(!own)bonus+=enemy?12:24;
   }
   if(t==2||t==3||t==4||t==5){
    int mobility=0;
    for(int d=t==2?8:t==3?4:0;d<(t==2?16:t==4?4:8);d++)
     for(int j=i+dirs[d];!(j&136)&&x[j]*c<=0;j+=dirs[d]){
      bool unsafe=false;
      for(int offset:{15,17}){int a=j+offset*c;if(!(a&136)&&x[a]==-c)unsafe=true;}
      if(!unsafe)mobility++;
      if(x[j]||t==2)break;
     }
    bonus+=mobility*(t==5?1:3);
   }
   if(t==6){kings+=c*center;bonus=r==0&&(f==6||f==2)?35:0;}
   
   if((t==2||t==3)&&r==0)bonus-=22;
   score+=c*(val[t]+bonus);
  }
  for(int w:{0,1}){
   int c=w?1:-1;if(bish[w]>=2)score+=c*32;
   for(int f=1;f<=8;f++)if(pawns[w][f]){
    if(pawns[w][f]>1)score-=c*16;
    if(!pawns[w][f-1]&&!pawns[w][f+1])score-=c*12;
   }
  }
  for(int c:{1,-1}){
   int a=find(x,x+128,6*c)-x;
   int danger=0;
   for(int j=0;j<8;j++){
    int b=a+dirs[j];
    if(!(b&136)&&attacked(b,c))danger++;
   }
   for(int d=-1;d<=1;d++){
    int b=a+16*c+d;
    if(!(b&136)&&x[b]==c)score+=14*c*middle/256;
   }
   score-=c*(danger*danger*7+((a%16>=3&&a%16<=5)?35:0))*middle/256;
  }
  return s*(score+kings*(1536-10*middle)/256);
 }
};
long long perft(Board b,int d){
 if(!d)return 1;
 long long n=0;for(auto m:b.moves())n+=perft(b.play(m),d-1);return n;
}
Clock::time_point endTime;
vector<string> historyKeys;
int nodes;
Move best;
unordered_map<string,int> rootPreference;
struct Entry{size_t key;Move m;int depth,score,bound;};
int historyScore[2][128][128]={};
Entry table[1<<18];
Move killers[65];
int search(Board b,int d,int lo,int hi,int ply){
 if((++nodes&255)==0&&Clock::now()>=endTime)throw 1;
 auto v=b.moves();bool check=b.check(b.s);
 if(v.empty())return check?ply-30000:0;
 string k=b.key();
 if(ply&&(b.half>=100||b.dead()||count(historyKeys.begin(),historyKeys.end(),k)>=2))return 0;
 if(ply>=64)return b.eval();
 if(d<=0&&!check){
  lo=max(lo,b.eval());if(lo>=hi)return lo;
 }
 size_t h=hash<string>{}(k)^size_t(b.half);
 Entry &e=table[h%size(table)];
 bool hit=e.key==h&&e.depth>0;
 if(ply&&hit&&e.depth>=d&&d>0&&abs(e.score)<29000&&
    (!e.bound||(e.bound==1?e.score>=hi:e.score<=lo)))return e.score;
 Move hint=!ply?best:hit?e.m:Move{};
 for(auto &m:v){
  if(m.a==hint.a&&m.b==hint.b&&m.p==hint.p)m.order+=100000;
  else if(!b.x[m.b]&&!m.p){
   m.order+=historyScore[b.s==1][m.a][m.b];
   if(m.a==killers[ply].a&&m.b==killers[ply].b)m.order+=1200;
  }
 }
 int initial=lo;Move chosen{};
 sort(v.begin(),v.end(),[](Move a,Move b){return a.order>b.order;});
 historyKeys.push_back(k);
 int i=0;
 for(auto m:v){
  bool quiet=!b.x[m.b]&&!m.p&&m.b!=b.ep;
  if(d<=0&&!check&&quiet)continue;
  Board y=b.play(m);
  int reduce=i>=5&&d>=3&&quiet&&!check&&!y.check(y.s);
  int bonus=0;
  if(!ply && !rootPreference.empty()){
   auto preference=rootPreference.find(m.name());
   if(preference!=rootPreference.end())bonus=preference->second;
  }
  int z=i++?-search(y,d-1-reduce,bonus-lo-1,bonus-lo,ply+1)+bonus
           :-search(y,d-1,bonus-hi,bonus-lo,ply+1)+bonus;
  if(i>1&&z>lo&&(reduce||z<hi))z=-search(y,d-1,bonus-hi,bonus-lo,ply+1)+bonus;
  if(z>lo){lo=z;chosen=m;if(!ply)best=m;if(lo>=hi){if(quiet&&d>0){killers[ply]=m;int &h=historyScore[b.s==1][m.a][m.b];h+=d*d;if(h>800)h/=2;}break;}}
 }
 if(d>0)e={h,chosen,d,lo,lo>=hi?1:lo<=initial?-1:0};
 historyKeys.pop_back();return lo;
}
int main(){
 string start="rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1",line;
 Board b(start);
 while(getline(cin,line)){
  istringstream in(line);string cmd,t;in>>cmd;
  if(cmd=="quit")break;
  if(cmd=="uci")cout<<"id name Ember 5\nid author Codex\nuciok"<<endl;
  if(cmd=="isready")cout<<"readyok"<<endl;
  if(cmd=="position"){
   rootPreference.clear();
   in>>t;string fen=start;
   if(t=="fen"){fen="";for(int i=0;i<6;i++){in>>t;fen+=t+" ";}}
   b=Board(fen);historyKeys.clear();in>>t;
   while(in>>t){
    bool ok=false;for(auto m:b.moves())if(m.name()==t){historyKeys.push_back(b.key());b=b.play(m);ok=true;break;}
    if(!ok){cout<<"illegal "<<t<<endl;break;}
   }
  }
  if(cmd=="perft"){int d;in>>d;cout<<perft(b,d)<<endl;}
  if(cmd=="status"){
   auto v=b.moves();
   if(v.empty())cout<<(b.check(b.s)?"mate":"stalemate");
   else if(b.dead()||b.half>=100||count(historyKeys.begin(),historyKeys.end(),b.key())>=2)cout<<"draw";
   else {cout<<"legal";for(auto m:v)cout<<" "<<m.name();}
   cout<<endl;
  }
  if(cmd=="style"){
   rootPreference.clear();
   int bonus;
   while(in>>t>>bonus)rootPreference[t]=clamp(bonus,0,24);
  }
  if(cmd=="go"){
   int ms=1000,depth=50;while(in>>t){if(t=="movetime")in>>ms;if(t=="depth")in>>depth;}
   auto v=b.moves();if(v.empty()){cout<<"bestmove 0000"<<endl;continue;}
   best=v.front();Move done=best;auto size=historyKeys.size();nodes=0;memset(historyScore,0,sizeof(historyScore));memset(table,0,sizeof(table));fill(begin(killers),end(killers),Move{});
   endTime=Clock::now()+chrono::milliseconds(ms);
   try{for(int d=1;d<=depth;d++){
    int z=search(b,d,-32000,32000,0);done=best;
    cout<<"info depth "<<d<<" nodes "<<nodes<<" pv "<<done.name()<<endl;
    if(z>29000)break;
   }}catch(int){historyKeys.resize(size);}
   cout<<"bestmove "<<done.name()<<endl;
  }
 }
}
