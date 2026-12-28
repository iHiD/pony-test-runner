// A ponyc plugin that tags each print in main.pony with its line.
//
// `env.out` is an actor, so a print sent to it can reach stdout after later
// world calls. The plugin turns the receiver of `X.out.print(...)`, `write`,
// `printv` and `writev` into `_WorldsStdoutTemplates.out(X.out)`, which
// sends the text on the calls pipe at once, as @stdout_written with the
// print's line. The template is in program/_worlds_stdout.pony.
#include "worlds_ast.h"
#include <stdlib.h>

static ast_t* tpl_out = NULL;

static bool is_print(const char* method)
{
  return strcmp(method, "print") == 0 || strcmp(method, "write") == 0 ||
    strcmp(method, "printv") == 0 || strcmp(method, "writev") == 0;
}

static void wrap_print(ast_t* call)
{
  ast_t* dot = ast_child(call);
  if(ast_id(dot) != TK_DOT || !is_print(ast_name(ast_childidx(dot, 1))))
    return;
  ast_t* receiver = ast_child(dot);
  if(ast_id(receiver) != TK_DOT ||
    strcmp(ast_name(ast_childidx(receiver, 1)), "out") != 0)
    return;
  ast_t* wrapped = worlds_copy(tpl_out, call, worlds_first_line(call));
  ast_t* slot = worlds_find_ref(wrapped, "placeholder");
  ast_replace(&slot, ast_dup(receiver));
  ast_replace(&receiver, wrapped);
}

static void walk(ast_t* ast)
{
  if(ast_id(ast) == TK_CALL)
    wrap_print(ast);
  for(ast_t* c = ast_child(ast); c != NULL; c = ast_sibling(c))
    walk(c);
}

void pony_plugin_visit_ast(const ast_t* program, pass_opt_t* opt,
  pass_id pass, void* user_data)
{
  (void)opt;
  (void)user_data;
  if(pass != PASS_SYNTAX)
    return;
  ast_t* main_module = worlds_find_module(program, "/main.pony");
  ast_t* members = worlds_find_primitive(
    worlds_find_module(program, "/_worlds_stdout.pony"),
    "_WorldsStdoutTemplates");
  ast_t* out_body = worlds_template(members, "out");
  tpl_out = out_body != NULL ? ast_child(out_body) : NULL;
  if(main_module == NULL || tpl_out == NULL)
  {
    // The build falls back to the plain program when this build fails.
    fprintf(stderr, "worlds_stdout: main.pony or _worlds_stdout.pony is missing\n");
    exit(1);
  }
  walk(main_module);
}
