/* Private helper for paired-install.sh. No device discovery, pairing or
 * mounting. Only the wrapper compiling a validated build enables updates. */
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <plist/plist.h>
#include <libimobiledevice/libimobiledevice.h>
#include <libimobiledevice/installation_proxy.h>
#include <libimobiledevice/afc.h>
#include <libimobiledevice/house_arrest.h>

#define BUNDLE "com.lzy.PhysicsInk.Pad"
#define LABEL "PhysicsInk.LocalBuild"
#define CHECK(expr) do { int e_=(expr); if (e_) { \
  fprintf(stderr, "%.*s failed (%d)\n", (int)strcspn(#expr,"("), #expr, e_); goto done; \
} } while (0)

static const char *value(plist_t dict, const char *key) {
    plist_t node = dict ? plist_dict_get_item(dict, key) : NULL;
    const char *str = node ? plist_get_string_ptr(node, NULL) : NULL;
    return str ? str : "";
}

/* Return 0 for an explicit negative lookup, 1 for the requested build, -1
 * for a transport error or unexpected build. Never list all applications. */
static int lookup(instproxy_client_t ipc, const char *expected) {
    const char *ids[] = { BUNDLE, NULL };
    plist_t apps = NULL;
    int found = -1;
    plist_t attrs = instproxy_client_options_new();
    instproxy_client_options_set_return_attributes(attrs, "CFBundleIdentifier",
        "CFBundleVersion", "CFBundleShortVersionString", NULL);
    CHECK(instproxy_lookup(ipc, ids, attrs, &apps));
    if (!apps || plist_get_node_type(apps) != PLIST_DICT) {
        fputs("No valid response to the app lookup.\n", stderr);
        goto done;
    }
    plist_t app = plist_dict_get_item(apps, BUNDLE);
    if (!app) { puts(BUNDLE " not installed"); found = 0; goto done; }
    const char *version = value(app, "CFBundleVersion");
    printf(BUNDLE " installed  %s  build %s\n", value(app, "CFBundleShortVersionString"), version);
    if (expected && strcmp(version, expected)) {
        fputs("Device build number does not match the signed build.\n", stderr);
        goto done;
    }
    found = 1;
done:
    if (apps) plist_free(apps);
    instproxy_client_options_free(attrs);
    return found;
}

static int report(idevice_t dev) {
    house_arrest_client_t house = NULL;
    afc_client_t afc = NULL;
    plist_t result = NULL;
    uint64_t handle = 0;
    int rc = 1;
    CHECK(house_arrest_client_start_service(dev, &house, LABEL));
    CHECK(house_arrest_send_command(house, "VendDocuments", BUNDLE));
    CHECK(house_arrest_get_result(house, &result));
    if (strcmp(value(result,"Status"), "Complete")) {
        fprintf(stderr, "File sharing unavailable (%s).\n", value(result, "Error"));
        goto done;
    }
    CHECK(afc_client_new_from_house_arrest_client(house, &afc));
    int e=afc_file_open(afc, "Documents/InkCheck.json", AFC_FOPEN_RDONLY, &handle);
    if (e==AFC_E_OBJECT_NOT_FOUND) e=afc_file_open(afc, "InkCheck.json", AFC_FOPEN_RDONLY, &handle);
    if (e) { fprintf(stderr,"InkCheck.json unavailable (%d).\n",e); goto done; }
    char buf[65537];
    uint32_t count = 0;
    while (count < sizeof buf) {
        uint32_t n = 0;
        int error = afc_file_read(afc, handle, buf + count, (uint32_t)sizeof(buf)-count, &n);
        if (error == AFC_E_END_OF_DATA) break;
        if (error) { fprintf(stderr, "Unable to read InkCheck.json (%d)\n", error); goto done; }
        if (!n) break;
        count += n;
    }
    if (!count || count == sizeof buf) { fputs("Empty or oversized report.\n", stderr); goto done; }
    if (fwrite(buf, 1, count, stdout) != count) goto done;
    putchar('\n');
    rc = 0;
done:
    if (handle) afc_file_close(afc, handle);
    if (afc) afc_client_free(afc);
    if (result) plist_free(result);
    if (house) house_arrest_client_free(house);
    return rc;
}

#ifdef SIGNED_BUILD
#include <stdatomic.h>
#include <unistd.h>
static atomic_int install_status = 0;
static void feedback(plist_t cmd, plist_t status, void *context) {
    (void)cmd;(void)context;
    const char *phase = value(status,"Status");
    char *name=NULL, *desc=NULL;
    uint64_t code=0;
    instproxy_status_get_error(status,&name,&desc,&code);
    if (name || desc || code) {
        fprintf(stderr,"iPadOS %s 0x%llx %.850s\n",name ? name : "error",(unsigned long long)code,desc ? desc : "");
        free(name);free(desc);
        atomic_store(&install_status,-1);
        return;
    }
    if (!strcmp(phase,"Complete")) atomic_store(&install_status,1);
}
/* Installed iPadOS independently verifies the profile and signature. We use an
 * isolated, random staging filename and only remove this transfer when done. */
static int transfer(idevice_t dev, instproxy_client_t ipc, int update) {
    afc_client_t afc = NULL;
    uint64_t handle = 0;
    int rc = 1, staging = 0;
    char path[96];
    plist_t options = NULL;
    snprintf(path, sizeof path, "PublicStaging/PhysicsInk-%08x%08x%08x%08x.app",
             arc4random(), arc4random(), arc4random(), arc4random());
    CHECK(afc_client_start_service(dev, &afc, LABEL));
    char **directory = NULL;
    int err = afc_get_file_info(afc, "PublicStaging", &directory);
    if (directory) afc_dictionary_free(directory);
    if (err == AFC_E_OBJECT_NOT_FOUND)
        err = afc_make_directory(afc, "PublicStaging");
    if (err != AFC_E_OBJECT_EXISTS && err != AFC_E_SUCCESS) {
        fprintf(stderr, "Cannot open PublicStaging (%d).\n", err);
        goto done;
    }
    CHECK(afc_make_directory(afc,path));
    staging = 1;
    char block[1024 * 128], name[2049], dst[2200];
    size_t total=0;
    while (1) {
        struct {uint32_t dir;uint32_t size;uint64_t bytes;} info;
        if (fread(&info,sizeof(info),1,stdin)!=1) goto done;
        if (!info.size) break;
        if (info.size>=sizeof(name) || info.bytes>200000000 ||
            fread(name,1,info.size,stdin)!=info.size) goto done;
        name[info.size]='\0';
        if (name[0]=='/' || strstr(name,"..") || strlen(name)!=info.size) goto done;
        snprintf(dst,sizeof(dst),"%s/%s",path,name);
        if(info.dir){ CHECK(afc_make_directory(afc,dst));continue; }
        CHECK(afc_file_open(afc, dst, AFC_FOPEN_WRONLY, &handle));
        while(info.bytes) {
            uint32_t amount=(uint32_t)(info.bytes>sizeof(block)?sizeof(block):info.bytes);
            if(fread(block,1,amount,stdin)!=amount)goto done;
            uint32_t pos=0;
            while(pos<amount){
                uint32_t sent=0;
                CHECK(afc_file_write(afc,handle,block+pos,amount-pos,&sent));
                if (!sent) goto done;
                pos+=sent;
            }
            info.bytes-=amount;
            total+=amount;
        }
        err=afc_file_close(afc,handle);
        handle=0;
        if (err) goto done;
    }
    if (ferror(stdin) || !total) goto done;
    fprintf(stderr,"Transferred %zu bytes. Requesting iPadOS developer verification.\n",total);
    options=instproxy_client_options_new();
    instproxy_client_options_add(options,"PackageType","Developer",NULL);
    if (update) {CHECK(instproxy_upgrade(ipc,path,options,feedback,NULL));}
    else {CHECK(instproxy_install(ipc,path,options,feedback,NULL));}
    for(int i=0;i<1500 && !atomic_load(&install_status);i++) usleep(100000);
    if (atomic_load(&install_status)!=1) {
        if (!atomic_load(&install_status)) fputs("No iPadOS installation callback.\n",stderr);
        goto done;
    }
    rc = 0;
done:
    if (handle) afc_file_close(afc, handle);
    if (options) instproxy_client_options_free(options);
    if (staging) {
        int cleanup = afc_remove_path_and_contents(afc, path);
        if (cleanup != AFC_E_SUCCESS && cleanup != AFC_E_OBJECT_NOT_FOUND)
            fprintf(stderr, "Could not remove staging file %s (%d).\n", path, cleanup);
    }
    if (afc) afc_client_free(afc);
    return rc;
}
#endif

int main(int argc, char **argv) {
    idevice_t dev = NULL;
    instproxy_client_t ipc = NULL;
    const char *udid = getenv("PHYSICS_IPAD");
    int rc = 1;
    if (!udid || !*udid || argc != 2) return 64;
    CHECK(idevice_new_with_options(&dev, udid, IDEVICE_LOOKUP_USBMUX));
    if (!strcmp(argv[1], "--report")) { rc = report(dev); goto done; }
    CHECK(instproxy_client_start_service(dev, &ipc, LABEL));
    int installed = lookup(ipc, NULL);
    if (installed < 0) goto done;
    if (!strcmp(argv[1], "--status")) { rc = 0; goto done; }
#ifdef SIGNED_BUILD
    const char *version = getenv("PHYSICS_VERSION");
    if (!strcmp(argv[1], "--install") && version && *version) {
        if (transfer(dev, ipc, installed)) goto done;
        instproxy_client_free(ipc);
        ipc = NULL;
        CHECK(instproxy_client_start_service(dev, &ipc, LABEL));
        if (lookup(ipc, version) == 1) rc = 0;
    }
#endif
done:
    if (ipc) instproxy_client_free(ipc);
    if (dev) idevice_free(dev);
    return rc;
}
