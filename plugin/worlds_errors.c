// A ponyc plugin that writes the compiler's errors as @error_raised events.
//
// ponyc prints its errors and then unloads its plugins while the list of
// errors still exists. When ponyc unloads this plugin, it writes one line for
// each error to the file named by WORLDS_ERRORS, and bin/build-program.sh
// passes the file on to the calls pipe.
//
// ponyc calls a plugin's visit only once every file has parsed and passed the
// syntax pass, so if the visit never ran, the errors are syntax errors. Only
// the first syntax error is sent, because the rest often follow from it.
#include <platform.h>
#include "ast/error.h"
#include "pass/pass.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static bool parsed = false;

void pony_plugin_visit_ast(const ast_t* program, pass_opt_t* opt,
  pass_id pass, void* user_data)
{
  (void)program;
  (void)opt;
  (void)user_data;
  if(pass == PASS_SYNTAX)
    parsed = true;
}

static void put_field(FILE* f, const char* s)
{
  for(; s != NULL && *s; s++)
    switch(*s)
    {
      case '\t': fputs("\\t", f); break;
      case '\n': fputs("\\n", f); break;
      case '\r': fputs("\\r", f); break;
      case '\\': fputs("\\\\", f); break;
      default: fputc(*s, f);
    }
}

// The file's name from the program's folder, which is the build's working
// folder.
static const char* relative(const char* file, const char* dir)
{
  size_t n = strlen(dir);
  if(file != NULL && strncmp(file, dir, n) == 0 && file[n] == '/')
    return file + n + 1;
  return file;
}

// The error as ponyc prints it, with the source line and a caret.
static void put_raw_part(FILE* f, errormsg_t* e, const char* dir, bool info)
{
  char buf[64];
  if(info)
    put_field(f, "Info: ");
  if(e->file != NULL)
  {
    put_field(f, relative(e->file, dir));
    snprintf(buf, sizeof buf, ":%zu:%zu: ", e->line, e->pos);
    put_field(f, buf);
  }
  put_field(f, e->msg);
  if(e->source != NULL)
  {
    put_field(f, "\n");
    put_field(f, e->source);
    put_field(f, "\n");
    for(size_t i = 1; i < e->pos; i++)
      put_field(f, " ");
    put_field(f, "^");
  }
}

void pony_plugin_final(pass_opt_t* opt, void* user_data)
{
  (void)user_data;
  const char* path = getenv("WORLDS_ERRORS");
  if(path == NULL)
    return;
  FILE* f = fopen(path, "w");
  if(f == NULL)
    return;
  char dir[4096];
  if(getcwd(dir, sizeof dir) == NULL)
    dir[0] = '\0';
  const char* prefix = "syntax error: ";
  for(errormsg_t* e = errors_get_first(opt->check.errors); e != NULL;
    e = e->next)
  {
    const char* msg = e->msg != NULL ? e->msg : "";
    if(!parsed && strncmp(msg, prefix, strlen(prefix)) == 0)
      msg += strlen(prefix);
    fputs("@error_raised\t", f);
    fputs(parsed ? "compile" : "syntax", f);
    fputc('\t', f);
    if(e->line > 0)
      fprintf(f, "%zu", e->line);
    fputs("\t\t", f);
    put_field(f, msg);
    for(errormsg_t* i = e->frame; i != NULL; i = i->frame)
    {
      put_field(f, "\n");
      put_field(f, i->msg);
    }
    if(e->file != NULL)
    {
      fputs("\tfile\t", f);
      put_field(f, relative(e->file, dir));
    }
    if(e->pos > 0)
      fprintf(f, "\tstart_column\t%zu", e->pos);
    fputs("\traw\t", f);
    put_raw_part(f, e, dir, false);
    for(errormsg_t* i = e->frame; i != NULL; i = i->frame)
    {
      put_field(f, "\n");
      put_raw_part(f, i, dir, true);
    }
    fputc('\n', f);
    if(!parsed)
      break;
  }
  fclose(f);
}
