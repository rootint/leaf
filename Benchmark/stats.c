#include <stdio.h>
#include <stdlib.h>
#include <libproc.h>
#include <sys/resource.h>
#include <unistd.h>
#include <mach/mach_time.h>
#include <time.h>
#include <string.h>
int main(int argc,char **argv){
 mach_timebase_info_data_t tb;
 mach_timebase_info(&tb);
 int pids[8192], watched[64],count=0;
 char names[64][64];
 printf("epoch,pid,app,footprint_bytes,cpu_ms,energy_nj,intr_wakeups,idle_wakeups,writes\n");
 for(int k=0;k<7200 && access("stop.sample",F_OK);k++){
  if(k%12==0){
   int n=proc_listallpids(pids,sizeof(pids));count=0;
   for(int i=0;i<n&&i<8192&&count<64;i++){
    char name[1024]={};
    if(proc_name(pids[i],name,sizeof(name))>0 && (!strcmp(name,"Leaf Metal")|| !strncmp(name,"plugin_host-",12)||!strcmp(name,"sublime_text"))){
     watched[count]=pids[i];snprintf(names[count],64,"%s",name);count++;
    }
   }
  }
  double t=clock_gettime_nsec_np(CLOCK_REALTIME)*1e-9;
  for(int j=0;j<count;j++){
   struct rusage_info_v6 r={0};
   if(!proc_pid_rusage(watched[j],RUSAGE_INFO_V6,(rusage_info_t *)&r)){
    printf("%.4f,%d,%s,%llu,%.6f,%llu,%llu,%llu,%llu\n",t,watched[j],names[j],r.ri_phys_footprint,(r.ri_user_time+r.ri_system_time)*1e-6*tb.numer/tb.denom,r.ri_energy_nj,r.ri_interrupt_wkups,r.ri_pkg_idle_wkups,r.ri_logical_writes);
   }
  }
  fflush(stdout);usleep(250000);
 }
}
