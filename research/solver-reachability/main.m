#import <Foundation/Foundation.h>
#include "Level.h"
@interface LevelStatic (P)
- (BOOL)isUnenterableFeatureAtCoord:(THCoordinate)c forState:(int64_t)s;
@end
#include <mach/mach_time.h>
static double now(){ static mach_timebase_info_data_t tb; if(!tb.denom) mach_timebase_info(&tb); return (double)mach_absolute_time()*tb.numer/tb.denom/1e9; }
static uint64_t rng=88172645463325252ULL; static uint64_t rnd(){ rng^=rng<<13; rng^=rng>>7; rng^=rng<<17; return rng; }
static void orf(NSMutableArray *a,int x,int y,NSInteger f){ int i=x+(y<<4); a[i]=@([a[i] integerValue]|f); }

// ---- open-addressing hash: state -> index ----
typedef struct { uint64_t *keys; uint32_t *vals; uint64_t mask; uint64_t n; } HMap;
static void hinit(HMap*h,uint64_t cap){ uint64_t c=1; while(c<cap*2)c<<=1; h->keys=malloc(c*8); memset(h->keys,0xff,c*8); h->vals=malloc(c*4); h->mask=c-1; h->n=0; }
static inline uint64_t hh(uint64_t k){ k^=k>>33; k*=0xff51afd7ed558ccdULL; k^=k>>33; return k; }
static int64_t hget(HMap*h,uint64_t k){ uint64_t i=hh(k)&h->mask; while(h->keys[i]!=~0ULL){ if(h->keys[i]==k) return h->vals[i]; i=(i+1)&h->mask;} return -1; }
static uint32_t hput(HMap*h,uint64_t k,uint32_t v,int*isNew){ uint64_t i=hh(k)&h->mask; while(h->keys[i]!=~0ULL){ if(h->keys[i]==k){*isNew=0; return h->vals[i];} i=(i+1)&h->mask;} h->keys[i]=k; h->vals[i]=v; h->n++; *isNew=1; return v; }

static int64_t fullTurn(LevelStatic*L,int64_t s,int m){
  if(m!=LevelMovementWait && ![L canTheseusMove:(LevelDirection)m forState:s]) return -1;
  int64_t r=[L stateAfterMovingTheseus:(LevelMovement)m forState:s];
  if([L isTheseusDeadForState:r]) return -2;
  for(int k=0;k<2;k++){ LevelMovement mm=[L minotaurDecisionForState:r]; r=[L stateAfterMovingMinotaur:mm forState:r]; if([L isTheseusDeadForState:r]) return -2; }
  if(r==s) return -1;
  return r;
}

int main(int argc,const char**argv){ @autoreleasepool{
  int W=atoi(argv[1]), nsp=atoi(argv[2]), nweak=atoi(argv[3]), ngroove=atoi(argv[4]); int runOld=atoi(argv[5]); rng+=atoi(argv[6]);
  NSMutableArray *a=MakeEmptyFeatureArray().mutableCopy;
  for(int i=0;i<256;i++) a[i]=@([a[i] integerValue] & ~LevelTileFlagExit);
  orf(a,W-1,W-1,LevelTileFlagExit);
  // random interior walls (~30% of edges), two-sided
  for(int y=0;y<W;y++)for(int x=0;x<W;x++){
    if(x<W-1 && rnd()%100<30){ orf(a,x,y,LevelTileFlagWallE); orf(a,x+1,y,LevelTileFlagWallW); }
    if(y<W-1 && rnd()%100<30){ orf(a,x,y,LevelTileFlagWallN); orf(a,x,y+1,LevelTileFlagWallS); }
  }
  unsigned char used[256]={0}; used[(W-1)+((W-1)<<4)]=1;
  #define PICK(xx,yy) do{ do{ xx=rnd()%W; yy=rnd()%W; }while(used[xx+(yy<<4)]); used[xx+(yy<<4)]=1; }while(0)
  for(int i=0;i<nsp;i++){int x,y;PICK(x,y);orf(a,x,y,LevelTileFlagSpikes);}
  for(int i=0;i<nweak;i++){int x,y;PICK(x,y);orf(a,x,y,LevelTileFlagWeakFloor);}
  for(int g=0;g<ngroove;g++){ // horizontal grooves of length 4 in distinct rows
    int y=1+g*3, x0=1; for(int x=x0;x<x0+4;x++){ orf(a,x,y,LevelTileFlagGrooveH); used[x+(y<<4)]=1; } }
  LevelStatic *L=[[LevelStatic alloc] initWithSize:THSizeMake(W,W) initialFeatureArray:a];
  long bits=L.totalStateBitCount;
  printf("W=%d spikes=%d weak=%d grooves=%d  stateBits=%ld  encodedStates=%.3g\n",W,nsp,nweak,ngroove,bits,(double)(1LL<<bits));

  // ---- reachable-only solver ----
  double t0=now();
  HMap h; hinit(&h, 1<<20);
  uint64_t cap=1<<20, n=0; int64_t *st=malloc(cap*8); int32_t (*succ)[5]=malloc(cap*sizeof(*succ));
  // starts: all T,M with initial feature bits (0)
  for(int tx=0;tx<W;tx++)for(int ty=0;ty<W;ty++)for(int mx=0;mx<W;mx++)for(int my=0;my<W;my++){
    int64_t s=[L mutateState:0 theseusCoord:THCoordinateMake(tx,ty) minotaurCoord:THCoordinateMake(mx,my)];
    if([L isTheseusDeadForState:s]) continue;
    if([L isUnenterableFeatureAtCoord:THCoordinateMake(tx,ty) forState:s]||[L isUnenterableFeatureAtCoord:THCoordinateMake(mx,my) forState:s]) continue;
    int nw; hput(&h,s,(uint32_t)n,&nw); if(nw){ st[n++]=s; }
  }
  uint64_t nStarts=n;
  for(uint64_t i=0;i<n;i++){
    if(n+8>=cap){ cap*=2; st=realloc(st,cap*8); succ=realloc(succ,cap*sizeof(*succ)); }
    if(h.n*2>h.mask){ /* grow */ HMap h2; hinit(&h2,h.n*2); for(uint64_t j=0;j<n;j++){int nw;hput(&h2,st[j],(uint32_t)j,&nw);} free(h.keys);free(h.vals); h=h2; }
    int64_t s=st[i];
    if([L isTheseusOnExitForState:s]){ for(int m=0;m<5;m++) succ[i][m]=-1; continue; }
    for(int m=0;m<5;m++){
      int64_t r=fullTurn(L,s,m);
      if(r<0){ succ[i][m]=-1; continue; }
      int nw; uint32_t idx=hput(&h,r,(uint32_t)n,&nw); if(nw) st[n++]=r;
      succ[i][m]=idx;
    }
  }
  double t1=now();
  // reverse CSR (uint32) + BFS from wins
  uint32_t *cnt=calloc(n+1,4); for(uint64_t i=0;i<n;i++) for(int m=0;m<5;m++) if(succ[i][m]>=0) cnt[succ[i][m]+1]++;
  for(uint64_t i=0;i<n;i++) cnt[i+1]+=cnt[i];
  uint32_t *ins=malloc(n*4); memcpy(ins,cnt,n*4); uint32_t *pred=malloc((cnt[n]+1)*4);
  for(uint64_t i=0;i<n;i++) for(int m=0;m<5;m++) if(succ[i][m]>=0) pred[ins[succ[i][m]]++]=(uint32_t)i;
  uint16_t *dist=malloc(n*2); memset(dist,0xff,n*2); uint32_t *q=malloc(n*4); uint64_t qh=0,qt=0;
  for(uint64_t i=0;i<n;i++) if([L isTheseusOnExitForState:st[i]]){ dist[i]=0; q[qt++]=(uint32_t)i; }
  while(qh<qt){ uint32_t d=q[qh++]; for(uint32_t e=cnt[d];e<cnt[d+1];e++){ uint32_t p=pred[e]; if(dist[p]==0xffff){ dist[p]=dist[d]+1; q[qt++]=p; } } }
  double t2=now();
  long hardest=0, solvableStarts=0; for(uint64_t i=0;i<nStarts;i++) if(dist[i]!=0xffff){ solvableStarts++; if(dist[i]>hardest) hardest=dist[i]; }
  double bytesPerState = (8+20+4+2+4+4 + 5*4.0/1 /*pred upper bound*/ + 12/0.5)/1.0;
  printf("  reachable-only: starts=%llu reachable=%llu (%.4f%% of encoded)  explore=%.3fs bfs=%.3fs total=%.3fs  ~%.0f MB  hardestStart=%ld turns\n",
     nStarts,n,100.0*n/(double)(1LL<<bits),t1-t0,t2-t1,t2-t0, n*bytesPerState/1e6, hardest);

  { // single-start forward BFS from the hardest start (what a fixed level actually needs)
    int64_t best=-1; for(uint64_t i=0;i<nStarts;i++) if(dist[i]!=0xffff && dist[i]==hardest){ best=st[i]; break; }
    if(best>=0){ double s0=now(); HMap h1; hinit(&h1,1<<16); uint64_t c1=1<<16,n1=0; int64_t *q1=malloc(c1*8); uint16_t *d1=malloc(c1*2); int nw; hput(&h1,best,0,&nw); q1[n1]=best; d1[n1++]=0; long sol=-1;
      for(uint64_t i=0;i<n1 && sol<0;i++){ if([L isTheseusOnExitForState:q1[i]]){ sol=d1[i]; break; }
        for(int m=0;m<5;m++){ int64_t r=fullTurn(L,q1[i],m); if(r<0) continue; if(h1.n*2>h1.mask){HMap h2;hinit(&h2,h1.n*2);for(uint64_t j=0;j<n1;j++){int z;hput(&h2,q1[j],(uint32_t)j,&z);}free(h1.keys);free(h1.vals);h1=h2;}
          hput(&h1,r,(uint32_t)n1,&nw); if(nw){ if(n1+1>=c1){c1*=2;q1=realloc(q1,c1*8);d1=realloc(d1,c1*2);} q1[n1]=r; d1[n1++]=d1[i]+1; } } }
      printf("  single-start forward BFS (hardest start): visited=%llu  optimal=%ld turns  %.3fs\n", n1, sol, now()-s0); }
  }
  if(runOld){
    double o0=now(); LevelSolver *S=[[LevelSolver alloc] initWithLevel:L longestAllowedChain:128]; LevelSolverNode *nodes=[S solverNodes]; double o1=now();
    long oh=0; for(uint64_t i=0;i<nStarts;i++){ LevelSolverNode *nd=nodes+st[i]; if(nd->result==1 && nd->turnCount>oh) oh=nd->turnCount; }
    printf("  existing solver: %.3fs  ~%.0f MB  hardestStart(same starts)=%ld turns\n", o1-o0, (1LL<<bits)*330/1e6, oh);
  }
}}
