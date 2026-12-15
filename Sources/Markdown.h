// Minimal declarations for the cmark-gfm exports in the macOS SDK.
#include <stddef.h>
typedef struct cmark_node cmark_node;
typedef struct cmark_parser cmark_parser;
typedef struct cmark_syntax_extension cmark_syntax_extension;
void cmark_gfm_core_extensions_ensure_registered(void);
cmark_parser *cmark_parser_new(int);
cmark_syntax_extension *cmark_find_syntax_extension(const char *);
int cmark_parser_attach_syntax_extension(cmark_parser *, cmark_syntax_extension *);
void cmark_parser_feed(cmark_parser *, const char *, size_t);
cmark_node *cmark_parser_finish(cmark_parser *);
void cmark_parser_free(cmark_parser *);
void cmark_node_free(cmark_node *);
cmark_node *cmark_node_first_child(cmark_node *);
cmark_node *cmark_node_next(cmark_node *);
const char *cmark_node_get_type_string(cmark_node *);
const char *cmark_node_get_literal(cmark_node *);
const char *cmark_node_get_url(cmark_node *);
int cmark_node_get_heading_level(cmark_node *);
int cmark_node_get_list_type(cmark_node *);
int cmark_node_get_list_start(cmark_node *);
int cmark_node_get_start_line(cmark_node *);
unsigned short cmark_gfm_extensions_get_table_columns(cmark_node *);
_Bool cmark_gfm_extensions_get_tasklist_item_checked(cmark_node *);
#include <mach/mach.h>
static inline double leaf_memory_mib(void) {
    task_vm_info_data_t info = {0};
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count) != KERN_SUCCESS) return -1;
    return (double)info.phys_footprint / 1048576.0;
}
