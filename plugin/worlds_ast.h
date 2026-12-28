// Helpers shared by the Worlds plugins for ponyc.
//
// ponyc hands each plugin the program's parse tree after the syntax pass. The
// plugins change the tree of main.pony, which ponyc's plugin header asks
// plugins not to do, so they are built against the headers of the exact ponyc
// version in the image (see bin/build-plugins.sh).
//
// A plugin builds the calls it adds by copying template methods from a file
// the build adds to the student's folder, such as program/_worlds_trace.pony.
// Each copied node takes the position of the student's statement, so `__loc`
// in a template gives the student's line.
#ifndef WORLDS_AST_H
#define WORLDS_AST_H

#include <platform.h>
#include "ast/ast.h"
#include "pass/pass.h"
#include <stdio.h>
#include <string.h>

static bool worlds_ends_with(const char* s, const char* tail)
{
  size_t a = strlen(s), b = strlen(tail);
  return a >= b && strcmp(s + a - b, tail) == 0;
}

static const char* worlds_file_of(ast_t* module)
{
  source_t* s = ast_source(module);
  return (s != NULL && s->file != NULL) ? s->file : "";
}

// The module of the program's own package whose file name ends with `tail`,
// such as "/main.pony".
static ast_t* worlds_find_module(const ast_t* program, const char* tail)
{
  ast_t* package = ast_child((ast_t*)program);
  if(package == NULL)
    return NULL;
  for(ast_t* m = ast_child(package); m != NULL; m = ast_sibling(m))
    if(ast_id(m) == TK_MODULE && worlds_ends_with(worlds_file_of(m), tail))
      return m;
  return NULL;
}

// The members of the primitive named `name` in a module.
static ast_t* worlds_find_primitive(ast_t* module, const char* name)
{
  if(module == NULL)
    return NULL;
  for(ast_t* e = ast_child(module); e != NULL; e = ast_sibling(e))
    if(ast_id(e) == TK_PRIMITIVE && strcmp(ast_name(ast_child(e)), name) == 0)
      return ast_childidx(e, 4);
  return NULL;
}

// The body (a seq) of the method named `name` among `members`.
static ast_t* worlds_template(ast_t* members, const char* name)
{
  if(members == NULL)
    return NULL;
  for(ast_t* m = ast_child(members); m != NULL; m = ast_sibling(m))
    if(ast_id(m) == TK_FUN && strcmp(ast_name(ast_childidx(m, 1)), name) == 0)
      return ast_childidx(m, 6);
  return NULL;
}

static void worlds_setpos_all(ast_t* ast, source_t* src, size_t line,
  size_t pos)
{
  ast_setpos(ast, src, line, pos);
  for(ast_t* c = ast_child(ast); c != NULL; c = ast_sibling(c))
    worlds_setpos_all(c, src, line, pos);
}

// The last position in the source a node covers.
static void worlds_last_pos(ast_t* ast, size_t* line, size_t* pos)
{
  if(ast_line(ast) > *line || (ast_line(ast) == *line && ast_pos(ast) > *pos))
  {
    *line = ast_line(ast);
    *pos = ast_pos(ast);
  }
  for(ast_t* c = ast_child(ast); c != NULL; c = ast_sibling(c))
    worlds_last_pos(c, line, pos);
}

static void worlds_set_location(ast_t* ast, size_t line, size_t pos)
{
  if(ast_id(ast) == TK_LOCATION)
    ast_setpos(ast, ast_source(ast), line, pos);
  for(ast_t* c = ast_child(ast); c != NULL; c = ast_sibling(c))
    worlds_set_location(c, line, pos);
}

// A copy of a template expression for the node `at`, whose `__loc` gives
// `line`. The rest of the copy takes the last position in `at`, because
// ponyc rejects a use of a variable placed before its declaration.
static ast_t* worlds_copy(ast_t* tpl, ast_t* at, size_t line)
{
  ast_t* n = ast_dup(tpl);
  size_t last_line = 0, last_pos = 0;
  worlds_last_pos(at, &last_line, &last_pos);
  worlds_setpos_all(n, ast_source(at), last_line, last_pos);
  worlds_set_location(n, line, ast_pos(at));
  return n;
}

// The first reference to `name` in a tree.
static ast_t* worlds_find_ref(ast_t* ast, const char* name)
{
  if(ast_id(ast) == TK_REFERENCE && strcmp(ast_name(ast_child(ast)), name) == 0)
    return ast;
  for(ast_t* c = ast_child(ast); c != NULL; c = ast_sibling(c))
  {
    ast_t* r = worlds_find_ref(c, name);
    if(r != NULL)
      return r;
  }
  return NULL;
}

// Renames every identifier and string `from` in a tree to `to`.
static void worlds_rename(ast_t* ast, const char* from, const char* to,
  strtable_t* strtab)
{
  if((ast_id(ast) == TK_ID || ast_id(ast) == TK_STRING) &&
    strcmp(ast_name(ast), from) == 0)
    ast_set_name(ast, to, strtab);
  for(ast_t* c = ast_child(ast); c != NULL; c = ast_sibling(c))
    worlds_rename(c, from, to, strtab);
}

// The first line of the source a node covers. An operator's node has the
// operator's position, which can be on a later line than its left side.
static size_t worlds_first_line(ast_t* ast)
{
  size_t line = ast_line(ast);
  for(ast_t* c = ast_child(ast); c != NULL; c = ast_sibling(c))
  {
    size_t l = worlds_first_line(c);
    if(l != 0 && (line == 0 || l < line))
      line = l;
  }
  return line;
}

#endif
