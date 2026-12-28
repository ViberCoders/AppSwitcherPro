// cc tests/layout_test.c -lm -o /tmp/t && /tmp/t
#include "../Tweak/GSTLayout.h"
#include <assert.h>
#include <stdio.h>
#define NEAR(a,b,t) do{ if(fabs((a)-(b))>(t)){printf("FAIL line %d: %s = %f, wanted %f\n",__LINE__,#a,(double)(a),(double)(b));return 1;} }while(0)
int main(void){
    // iPhone SE (320x568), two rows: compare with the recording of the original.
    GSTMetrics m={320,568,12.5,8.5,140,false,true,0,4};
    NEAR(GSTCardWidth(m),197,1.5); NEAR(GSTCardHeight(m),349,1.5);
    NEAR(GSTCardTop(m),12.5,0.6);  NEAR(GSTPanelTop(m),420,1);
    for(long i=0;i<m.count;i++){ NEAR(GSTCardCenterX(m,i,GSTOffsetForIndex(m,i)),160,1e-6); }
    NEAR(GSTOffsetForIndex(m,3),0,0); NEAR(GSTContentWidth(m)-m.width,GSTMaxOffset(m),1e-9);
    // "no card" indexes never scroll out of the content
    NEAR(GSTOffsetForIndex(m,9223372036854775807L),GSTOffsetForIndex(m,0),0); NEAR(GSTOffsetForIndex(m,-1),GSTOffsetForIndex(m,0),0);
    for(long i=0;i<m.count;i++) assert(GSTNearestIndex(m,GSTOffsetForIndex(m,i)+30)==i);
    assert(GSTNearestIndex(m,1e6)==0&&GSTNearestIndex(m,-1e6)==m.count-1);
    // neighbours peek in on both sides
    double o=GSTOffsetForIndex(m,1); assert(GSTIsVisible(m,0,o,0)&&GSTIsVisible(m,2,o,0)&&!GSTIsVisible(m,3,o,0));
    // a slow drag settles on the nearest card, a flick moves on
    double p=GSTPitch(m);
    NEAR(GSTRestingOffset(m,p*1.1,p*1.1,0),p,1e-6); NEAR(GSTRestingOffset(m,p*1.1,p*1.2,1),2*p,1e-6);
    NEAR(GSTRestingOffset(m,0,-50,-2),0,1e-6);      NEAR(GSTRestingOffset(m,p*3,p*9,3),3*p,1e-6);
    // quick actions: hidden at rest, always slide back, and the finger picks the action next to it
    m.tail=GST_QA_ROOM; double rest=GSTOffsetForIndex(m,0);
    NEAR(GSTRestingOffset(m,rest+80,rest+300,3),rest,1e-6); NEAR(GSTRestingOffset(m,rest+80,rest+40,-1),rest,1e-6);
    assert(GSTActionX(320,GSTReveal(GSTPull(m,rest)))-29>=320); NEAR(GSTActionX(320,1),263,1e-6);
    assert(GSTActionAt(m,2,30,GSTActionY(m,0,2))==-1);
    for(int n=1;n<=5;n++) for(int i=0;i<n;i++){ assert(GSTActionAt(m,n,80,GSTActionY(m,i,n))==i); assert(GSTActionY(m,i,n)-25>=GSTCardTop(m)&&GSTActionY(m,i,n)+25<=GSTPanelTop(m)); }
    assert(GSTActionAt(m,2,80,560)==-1);
    // nothing overlaps, on any phone, any row count, either side
    double S[][2]={{320,568},{375,667},{414,736},{375,812},{390,844},{428,926}};
    for(int s=0;s<6;s++)for(int r=0;r<=5;r++)for(int t=0;t<2;t++)for(int h=0;h<2;h++){
        double e=(S[s][0]-56)/4; GSTMetrics q={S[s][0],S[s][1],s>2?47:12.5,s>2?34:8.5,r?r*e+(r-1)*8:0,t,h,0,3};
        double top=GSTCardTop(q),bot=top+GSTCardHeight(q);
        assert(top>=0&&bot<=q.height);
        if(r&&GSTScale(q)>GST_MIN_SCALE){ if(t)assert(top>=GSTPanelTop(q)+q.panelHeight); else assert(bot<=GSTPanelTop(q)); }
    }
    // no cards and one card are safe
    m.count=0; NEAR(GSTRestingOffset(m,5,5,0),0,0); m.count=1; m.tail=0; NEAR(GSTMaxOffset(m),0,0);
    // Control Center pages, with the tiles from the test phone: tall sliders in rows 3 and 4
    double t[]={0,0,148,222,148,148,296,296,296,296}, b[]={140,140,214,288,288,288,362,362,362,362}, st[8];
    int n=GSTPageStops(t,b,10,148,st,8); assert(n==3); NEAR(st[1],148,0); NEAR(st[2],296,0);
    // a tall tile across the page edge moves to the next page whole
    double t2[]={0,74,148,222}, b2[]={66,214,214,288}; n=GSTPageStops(t2,b2,4,148,st,8); assert(n>=2); 
    for(int i=1;i<n;i++) for(int k=0;k<4;k++) assert(!(t2[k]<st[i]-1&&b2[k]>st[i]+1)||st[i]==st[i-1]+148);
    double q[]={0,148,296}; NEAR(GSTPanelRest(q,3,0,10,0.5),148,0); NEAR(GSTPanelRest(q,3,0,900,4),148,0); NEAR(GSTPanelRest(q,3,296,500,3),296,0); NEAR(GSTPanelRest(q,3,148,160,0),148,0); NEAR(GSTPanelRest(q,3,148,140,-1),0,0);
    n=GSTPageStops(t,b,0,148,st,8); assert(n==1);
    NEAR(GSTRubber(50,0,100,140),50,0); assert(GSTRubber(-40,0,100,140)<0&&GSTRubber(-40,0,100,140)>-40); assert(GSTRubber(900,0,100,140)<240);
    // the Home Screen card adds one place on the right and moves nothing else
    { GSTMetrics a={320,568,12.5,8.5,140,0,1,GST_QA_ROOM,4}, b=a; b.home=1; double w=GSTPitch(a);
      for(long i=0;i<4;i++) NEAR(GSTOffsetForIndex(a,i),GSTOffsetForIndex(b,i),0);
      NEAR(GSTHomeCenterX(b,GSTHomeOffset(b)),160,1e-9); NEAR(GSTHomeCenterX(b,GSTOffsetForIndex(b,0)),160+w,1e-9);
      NEAR(GSTMaxOffset(b)-GSTMaxOffset(a),w,1e-9);
      NEAR(GSTRestingOffset(b,GSTOffsetForIndex(b,0)+5,GSTOffsetForIndex(b,0)+20,1),GSTHomeOffset(b),1e-9);
      NEAR(GSTRestingOffset(b,GSTHomeOffset(b)-5,GSTHomeOffset(b)-20,-1),GSTOffsetForIndex(b,0),1e-9);
      NEAR(GSTRestingOffset(b,GSTHomeOffset(b)+80,GSTHomeOffset(b)+90,0),GSTHomeOffset(b),1e-9);
      NEAR(GSTPull(b,GSTHomeOffset(b)),0,1e-9); assert(GSTPull(b,GSTOffsetForIndex(b,0))<0);
      b.count=0; NEAR(GSTMaxOffset(b),GST_QA_ROOM,0); NEAR(GSTHomeCenterX(b,0),160,0); }
    puts("layout: all checks passed"); return 0; }
