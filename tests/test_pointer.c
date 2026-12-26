// Only for verify_clicks.sh, on its private compositor and private bus.
#include <gio/gio.h>
#include <libei.h>
#include <linux/input-event-codes.h>
#include <poll.h>
#include <stdlib.h>
#include <unistd.h>
#include <stdio.h>
#include <string.h>
static struct ei *ctx;
static struct ei_device *pointer,*button;
static void pump(int ms){
    gint64 until=g_get_monotonic_time()+ms*1000;
    do {
        ei_dispatch(ctx);
        struct ei_event *ev;
        while((ev=ei_get_event(ctx))) {
            if(ei_event_get_type(ev)==EI_EVENT_SEAT_ADDED)
                ei_seat_bind_capabilities(ei_event_get_seat(ev), EI_DEVICE_CAP_POINTER_ABSOLUTE,EI_DEVICE_CAP_BUTTON,NULL);
            if(ei_event_get_type(ev)==EI_EVENT_DEVICE_RESUMED){
                struct ei_device *dev=ei_event_get_device(ev);
                if(ei_device_has_capability(dev,EI_DEVICE_CAP_POINTER_ABSOLUTE)) pointer=dev;
                if(ei_device_has_capability(dev,EI_DEVICE_CAP_BUTTON)) button=dev;
                ei_device_start_emulating(dev,1);
            }
            ei_event_unref(ev);
        }
        struct pollfd fd={ei_get_fd(ctx),POLLIN,0};
        poll(&fd,1,5);
    }while(g_get_monotonic_time()<until);
}
static void move(int x,int y){
    ei_device_pointer_motion_absolute(pointer,x,y);
    ei_device_frame(pointer,ei_now(ctx));
    pump(110);
}
static void press(int key,bool down){
    ei_device_button_button(button,key,down);
    ei_device_frame(button,ei_now(ctx));
    pump(down?75:550);
}
int main(void){
    if(g_strcmp0(getenv("WAYLAND_DISPLAY"),"stage-test") || !getenv("STAGE_TEST_PID") ||
       !getenv("XDG_RUNTIME_DIR") || !g_str_has_prefix(getenv("XDG_RUNTIME_DIR"),"/tmp/tmp."))return 2;
    GDBusConnection *bus=g_bus_get_sync(G_BUS_TYPE_SESSION,NULL,NULL);
    GVariant *v=g_dbus_connection_call_sync(bus,"org.freedesktop.DBus","/org/freedesktop/DBus",
        "org.freedesktop.DBus","GetConnectionUnixProcessID",g_variant_new("(s)","org.kde.KWin"),
        NULL,0,2000,NULL,NULL);
    guint pid=0;
    if(!v)return 3;
    g_variant_get(v,"(u)",&pid);
    if(pid!=(guint)atoi(getenv("STAGE_TEST_PID")))return 4;
    GUnixFDList *fds=NULL;
    GError *error=NULL;
    v=g_dbus_connection_call_with_unix_fd_list_sync(bus,"org.kde.KWin","/org/kde/KWin/EIS/RemoteDesktop",
        "org.kde.KWin.EIS.RemoteDesktop","connectToEIS",g_variant_new("(i)",2),NULL,0,2000,NULL,&fds,NULL,&error);
    if(!v){fprintf(stderr,"%s\n",error->message);return 5;}
    ctx=ei_new_sender(NULL);
    ei_configure_name(ctx,"Stage Shelf virtual click test");
    if(ei_setup_backend_fd(ctx,g_unix_fd_list_get(fds,0,NULL)))return 6;
    pump(400);
    if(!pointer||!button){fprintf(stderr,"No virtual pointer\n");return 7;}
    if(g_str_has_prefix(getenv("CLICK_CASE"),"files")){
        move(821,449);press(BTN_LEFT,true);
        const char *mode=getenv("CLICK_CASE");
        if(!strcmp(mode,"files-dolphin-slow")) { move(826,449);move(832,449);move(843,449); }
        move(878,630);move(718,635);move(419,639);
        if(!strcmp(mode,"files-full")) { move(0,640); pump(520); }
        if(g_str_has_prefix(mode,"files-label")) {
            move(0,640); pump(500);move(170,657);move(260,700);
            pump(670);move(140,600);pump(1250);
        } else if(strstr(mode,"-multi")) {
            // Stay on the swapped slot, including a little hand movement.
            bool reversed=!g_strcmp0(getenv("FIRST_CARD"),"target");
            int first=reversed ? 758 : 521, last=reversed ? 521 : 758;
            move(154,first);pump(1100);move(176,first+14);pump(650);
            move(154,last);
            if(!strcmp(mode,"files-multi-back")) {
                // Leave and re-enter that slot to deliberately revisit it.
                pump(1010);move(510,last);move(154,last);
                pump(1010);move(510,last);move(154,last);
            }
        } else if(!strcmp(mode,"files-mixed")) {
            move(65,723);pump(910);
            move(164,!g_strcmp0(getenv("FIRST_CARD"),"target") ? 522 : 758);
        } else if(g_str_has_prefix(mode,"files-stack")) {
            move(25,723);pump(910);
            if(!strcmp(mode,"files-stack-back")) {
                move(168,397);pump(930);move(154,640);
            } else move(164,522);
        } else {
            move(289,640);move(154,640);
        }
        if(!strcmp(mode,"files-cancel") || !strcmp(mode,"files-stack-cancel")) {
            press(BTN_LEFT,false);pump(560);
        } else {
            if(strcmp(mode,"files-pass")) pump(1050);
            move(435,653);move(789,655);move(988,656);press(BTN_LEFT,false);
        }
    } else if(!g_strcmp0(getenv("CLICK_CASE"),"desktop")){
        move(1500,870);press(BTN_LEFT,true);move(1710,940);press(BTN_LEFT,false);
        move(1800,814);press(BTN_LEFT,true);press(BTN_LEFT,false);
        pump(370);
        move(1802,816);press(BTN_LEFT,true);press(BTN_LEFT,false);
    } else if(!g_strcmp0(getenv("CLICK_CASE"),"select-strip")){
        move(120,540);press(BTN_LEFT,true);press(BTN_LEFT,false);
        move(630,660);pump(830);
    } else if(!g_strcmp0(getenv("CLICK_CASE"),"overlap-click")){
        move(150,540);press(BTN_LEFT,true);press(BTN_LEFT,false);
        move(60,540);press(BTN_LEFT,true);press(BTN_LEFT,false);
    } else if(!g_strcmp0(getenv("CLICK_CASE"),"proximity-drag")){
        move(1024,540);press(BTN_LEFT,true);move(805,540);move(560,540);
        move(291,540);press(BTN_LEFT,false);pump(280);
        move(291,540);press(BTN_LEFT,true);move(500,540);move(724,540);press(BTN_LEFT,false);
    } else if(!g_strcmp0(getenv("CLICK_CASE"),"return-preview")){
        move(115,538);press(BTN_LEFT,true);
        move(172,548);move(410,580);move(735,620);move(915,605);
        move(550,570);move(305,552);move(123,540);press(BTN_LEFT,false);
        pump(440);
    } else if(getenv("CLICK_CASE") && g_str_has_prefix(getenv("CLICK_CASE"),"return")){
        const char *mode=getenv("CLICK_CASE");
        bool solo=!strcmp(mode,"return-solo");
        bool one=!strcmp(mode,"return-empty")||!strcmp(mode,"return-stack");
        if(!solo){
            move(115,one?640:538);press(BTN_LEFT,true);move(170,538);move(425,580);move(670,600);press(BTN_LEFT,false);
        }
        move(solo?930:595,545);press(BTN_LEFT,true);move(500,545);move(350,540);
        move(!strcmp(mode,"return-edge")?0:115,540);pump(230);
        if(!strcmp(mode,"return-away")) { move(300,540); move(460,545); move(645,545); }
        press(BTN_LEFT,false);
        if(strcmp(mode,"return-away")) {
            move(112,one?640:solo?435:538);press(BTN_LEFT,true);press(BTN_LEFT,false);
        }
    } else if(!g_strcmp0(getenv("CLICK_CASE"),"minimize")){
        move(0,435);pump(300);move(115,435);press(BTN_LEFT,true);press(BTN_LEFT,false);
    } else if(!g_strcmp0(getenv("CLICK_CASE"),"reading")){
        move(138,540);pump(790);
        move(756,540);pump(310);
        move(144,740);pump(790);
        press(BTN_LEFT,true);press(BTN_LEFT,false);
    } else if(!g_strcmp0(getenv("CLICK_CASE"),"edges")){
        move(31,691);pump(540);
        move(125,640);pump(540);
        move(520,640);pump(300);
    } else if(!g_strcmp0(getenv("CLICK_CASE"),"mixedpick")){
        // Expand from the first icon, fold back, open via the third icon
        // and select the rear window in a three-application group.
        move(58,730);press(BTN_LEFT,true);press(BTN_LEFT,false);
        move(168,258);press(BTN_LEFT,true);press(BTN_LEFT,false);
        move(130,730);press(BTN_LEFT,true);press(BTN_LEFT,false);
        move(144,881);press(BTN_LEFT,true);press(BTN_LEFT,false);
    } else if(!g_strcmp0(getenv("CLICK_CASE"),"fold")){
        move(64,735);press(BTN_LEFT,true);press(BTN_LEFT,false);
        move(168,382);press(BTN_LEFT,true);press(BTN_LEFT,false);
    } else if(!g_strcmp0(getenv("CLICK_CASE"),"swap")){
        move(115,565);press(BTN_LEFT,true);press(BTN_LEFT,false);
        move(118,736);press(BTN_LEFT,true);press(BTN_LEFT,false);
        move(115,565);press(BTN_LEFT,true);press(BTN_LEFT,false);
    } else if(!g_strcmp0(getenv("CLICK_CASE"),"stack")){
        move(64,735);press(BTN_LEFT,true);press(BTN_LEFT,false);
        move(111,523);press(BTN_LEFT,true);press(BTN_LEFT,false);
        move(115,640);press(BTN_LEFT,true);press(BTN_LEFT,false);
        move(115,640);press(BTN_LEFT,true);press(BTN_LEFT,false);
    } else if(g_str_has_prefix(getenv("CLICK_CASE"),"peek-")){
        move(515,600);pump(200);
        move(0,640);pump(370);
        move(128,540);pump(350);
        move(600,605);pump(665);
        move(0,610);pump(310);
        move(120,540);press(BTN_LEFT,true);press(BTN_LEFT,false);
        if(g_str_has_prefix(getenv("CLICK_CASE"),"peek-swap-")){
            move(630,660);pump(830);
            if(!g_strcmp0(getenv("CLICK_CASE"),"peek-swap-band")){
                move(40,540);pump(480);
                move(242,540);pump(280);
                move(641,660);pump(640);
                move(42,540);pump(470);
                move(220,540);press(BTN_LEFT,true);press(BTN_LEFT,false);
            }
        } else if(!g_strcmp0(getenv("CLICK_CASE"),"peek-full") || !g_strcmp0(getenv("CLICK_CASE"),"peek-max")){
            move(115,552);press(BTN_LEFT,true);press(BTN_LEFT,false);pump(680);
            move(630,660);pump(780);
        }
    } else if(!g_strcmp0(getenv("CLICK_CASE"),"cover")){
        move(0,640);pump(480);
        move(510,640);pump(600);
        move(0,640);pump(470);
        move(510,640);pump(800);
    } else {
    move(115,538);press(BTN_LEFT,true);press(BTN_LEFT,false);
    move(118,742);press(BTN_LEFT,true);press(BTN_LEFT,false);
    move(120,538);press(BTN_RIGHT,true);press(BTN_RIGHT,false);
    move(110,640);press(BTN_LEFT,true);move(190,640);move(410,570);move(630,540);press(BTN_LEFT,false);
    }
    ei_unref(ctx);
    return 0;
}
