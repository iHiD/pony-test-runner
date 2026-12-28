// A ponyc plugin that adds the line tracer's calls to main.pony.
//
// Before each statement it adds `_WorldsLinesTemplates.line`, and after each
// assignment, and after each method call on a variable, it adds
// `_WorldsLinesTemplates.changed` for that variable. At the start of each
// method it adds `changed` for each parameter, on the method's line. The
// templates are in program/_worlds_lines.pony.
#include "worlds_ast.h"
#include <stdlib.h>

static strtable_t* strtab = NULL;
static ast_t* tpl_line = NULL;
static ast_t* tpl_changed = NULL;
static ast_t* tpl_last = NULL;
static int counter = 0;

static void walk(ast_t* ast, size_t line);

static ast_t* line_call(ast_t* at, size_t line)
{
  return worlds_copy(tpl_line, at, line);
}

static ast_t* changed_call(ast_t* at, size_t line, const char* name)
{
  ast_t* n = worlds_copy(tpl_changed, at, line);
  worlds_rename(n, "placeholder", name, strtab);
  return n;
}

static void insert_before(ast_t* seq, ast_t* stmt, ast_t* node)
{
  ast_t* prev = ast_previous(stmt);
  if(prev == NULL)
    ast_add(seq, node);
  else
    ast_add_sibling(prev, node);
}

// A name that can only be a local variable, a parameter or a field. Type
// names start with a capital letter, after any underscore.
static bool is_variable(const char* name)
{
  while(*name == '_')
    name++;
  return *name >= 'a' && *name <= 'z';
}

static const char* reference_name(ast_t* ast)
{
  switch(ast_id(ast))
  {
    case TK_VAR:
    case TK_LET:
    case TK_REFERENCE:
      return ast_name(ast_child(ast));
    case TK_DOT:
      // this.field
      if(ast_id(ast_child(ast)) == TK_THIS)
        return ast_name(ast_childidx(ast, 1));
      return NULL;
    default:
      return NULL;
  }
}

// Collects the names a statement sets, up to `max`. `x = ...`, `let x = ...`,
// `this.x = ...`, `(let a, let b) = ...`, and `arr(i)? = ...`, which sets an
// element of `arr`. A method call on a variable, such as `arr.push(1)`, counts
// as setting it, because the call can change it.
static size_t set_names(ast_t* stmt, const char** names, size_t max)
{
  size_t count = 0;
  if(ast_id(stmt) == TK_ASSIGN)
  {
    ast_t* lhs = ast_child(stmt);
    if(ast_id(lhs) == TK_TUPLE)
    {
      for(ast_t* part = ast_child(lhs); part != NULL; part = ast_sibling(part))
      {
        ast_t* inner = ast_id(part) == TK_SEQ ? ast_child(part) : part;
        const char* name = inner != NULL ? reference_name(inner) : NULL;
        if(name != NULL && is_variable(name) && count < max)
          names[count++] = name;
      }
      return count;
    }
    if(ast_id(lhs) == TK_CALL)
      lhs = ast_child(lhs);
    const char* name = reference_name(lhs);
    if(name != NULL && is_variable(name))
      names[count++] = name;
    return count;
  }
  if(ast_id(stmt) == TK_CALL)
  {
    ast_t* dot = ast_child(stmt);
    if(ast_id(dot) == TK_DOT && ast_id(ast_child(dot)) == TK_REFERENCE)
    {
      const char* name = ast_name(ast_child(ast_child(dot)));
      if(is_variable(name))
        names[count++] = name;
    }
  }
  return count;
}

// Replaces a seq's last statement, which sets `name`, with
// `let worlds_old_N = <statement>`, the change, and `consume worlds_old_N`.
// An assignment gives the variable's old value, and this keeps it as the
// seq's value.
static void replace_last(ast_t* stmt, size_t line, const char* name)
{
  char old[32];
  snprintf(old, sizeof old, "worlds_old_%d", counter++);
  ast_t* after = stmt;
  for(ast_t* t = ast_child(tpl_last); t != NULL; t = ast_sibling(t))
  {
    ast_t* n = worlds_copy(t, stmt, line);
    worlds_rename(n, "placeholder", name, strtab);
    worlds_rename(n, "worlds_old", old, strtab);
    ast_t* slot = worlds_find_ref(n, "worldsstmt");
    if(slot != NULL)
      ast_replace(&slot, ast_dup(stmt));
    after = ast_add_sibling(after, n);
  }
  ast_remove(stmt);
}

typedef enum
{
  // A method's or a lambda's body. Every statement gets a line call.
  BODY_METHOD,
  // A loop's body, which can run many times on the loop's line.
  BODY_LOOP,
  // A branch, such as an `if`'s `then`. A statement on the line that holds
  // the whole expression gets no line call of its own.
  BODY_BRANCH,
} body_kind_t;

// Adds the tracer's calls to the statements of a seq. `line` is the line of
// the statement that holds the seq. If `keep_value` is false, the seq's
// value is never used, so a change can follow its last statement.
static void instrument_seq(ast_t* seq, size_t line, body_kind_t kind,
  bool keep_value)
{
  ast_t* stmt = ast_child(seq);
  while(stmt != NULL)
  {
    ast_t* next = ast_sibling(stmt);
    if(ast_id(stmt) == TK_SEMI)
    {
      stmt = next;
      continue;
    }
    size_t stmt_line = worlds_first_line(stmt);
    walk(stmt, stmt_line);

    // A while loop sends its line each time it checks its condition.
    bool needs_line = ast_id(stmt) != TK_WHILE &&
      !(kind == BODY_BRANCH && stmt_line == line);
    if(needs_line)
      insert_before(seq, stmt, line_call(stmt, stmt_line));

    const char* names[16];
    size_t count = set_names(stmt, names, 16);
    if(count > 0)
    {
      if(next == NULL && keep_value)
      {
        if(count == 1 && ast_id(stmt) == TK_ASSIGN)
          replace_last(stmt, stmt_line, names[0]);
      } else {
        ast_t* after = stmt;
        for(size_t i = 0; i < count; i++)
          after = ast_add_sibling(after, changed_call(stmt, stmt_line, names[i]));
      }
    }
    stmt = next;
  }
}

// Adds a line call at the start of a condition, which runs each time the
// condition is checked.
static void instrument_condition(ast_t* seq, size_t line)
{
  walk(seq, line);
  ast_t* first = ast_child(seq);
  if(first != NULL)
    insert_before(seq, first, line_call(first, line));
}

// The method's body starts with a change for each parameter, on the
// method's line. A docstring has to stay first.
static void instrument_method(ast_t* method, ast_t* params, ast_t* body,
  bool keep_value)
{
  size_t line = ast_line(method);
  instrument_seq(body, line, BODY_METHOD, keep_value);
  ast_t* first = ast_child(body);
  if(first == NULL)
    return;
  ast_t* at = first;
  if(ast_id(method) != TK_LAMBDA && ast_id(first) == TK_STRING &&
    ast_sibling(first) != NULL)
    at = ast_sibling(first);
  for(ast_t* p = ast_child(params); p != NULL; p = ast_sibling(p))
    if(ast_id(p) == TK_PARAM)
      insert_before(body, at, changed_call(p, line, ast_name(ast_child(p))));
}

static void walk_children(ast_t* ast, size_t line)
{
  for(ast_t* c = ast_child(ast); c != NULL; c = ast_sibling(c))
    walk(c, line);
}

static void instrument_else(ast_t* else_body, size_t line)
{
  if(ast_id(else_body) == TK_SEQ)
    instrument_seq(else_body, line, BODY_BRANCH, true);
}

// `parent_line` is the line of the `if` that holds an elseif, or 0.
static void walk_if(ast_t* ast, size_t line, size_t parent_line)
{
  AST_GET_CHILDREN(ast, cond, then_body, else_body);
  if(parent_line != 0 && line != parent_line)
    instrument_condition(cond, line);
  else
    walk(cond, line);
  instrument_seq(then_body, line, BODY_BRANCH, true);
  if(ast_id(else_body) == TK_IF)
    walk_if(else_body, worlds_first_line(else_body), line);
  else
    instrument_else(else_body, line);
}

static void walk(ast_t* ast, size_t line)
{
  switch(ast_id(ast))
  {
    case TK_NEW:
    case TK_BE:
    case TK_FUN:
    {
      AST_GET_CHILDREN(ast, cap, id, typeparams, params, result, question,
        body);
      walk(params, line);
      if(ast_id(body) != TK_SEQ)
        return;
      // A constructor's and a behaviour's value is never used, and a
      // function that returns None gets `None` added at its end.
      bool keep_value = ast_id(ast) == TK_FUN && ast_id(result) != TK_NONE;
      instrument_method(ast, params, body, keep_value);
      return;
    }

    case TK_LAMBDA:
    {
      AST_GET_CHILDREN(ast, cap, id, typeparams, params, captures, result,
        question, body);
      walk(params, line);
      walk(captures, line);
      instrument_method(ast, params, body, true);
      return;
    }

    case TK_IF:
      walk_if(ast, line, 0);
      return;

    case TK_WHILE:
    {
      AST_GET_CHILDREN(ast, cond, body, else_body);
      instrument_condition(cond, line);
      instrument_seq(body, line, BODY_LOOP, true);
      instrument_else(else_body, line);
      return;
    }

    case TK_REPEAT:
    {
      AST_GET_CHILDREN(ast, body, cond, else_body);
      instrument_seq(body, line, BODY_LOOP, true);
      instrument_condition(cond, worlds_first_line(cond));
      instrument_else(else_body, line);
      return;
    }

    case TK_FOR:
    {
      AST_GET_CHILDREN(ast, ids, iterator, body, else_body);
      walk(iterator, line);
      instrument_seq(body, line, BODY_LOOP, true);
      // Each pass sets the loop's variables on the loop's line.
      const char* names[16];
      size_t count = 0;
      if(ast_id(ids) == TK_LET)
        names[count++] = ast_name(ast_child(ids));
      else if(ast_id(ids) == TK_TUPLE)
        for(ast_t* part = ast_child(ids); part != NULL; part = ast_sibling(part))
        {
          ast_t* let = ast_child(part);
          if(let != NULL && ast_id(let) == TK_LET && count < 16)
            names[count++] = ast_name(ast_child(let));
        }
      ast_t* first = ast_child(body);
      for(size_t i = 0; i < count && first != NULL; i++)
        insert_before(body, first, changed_call(first, line, names[i]));
      instrument_else(else_body, line);
      return;
    }

    case TK_CASE:
    {
      AST_GET_CHILDREN(ast, pattern, guard, body);
      walk(pattern, line);
      walk(guard, line);
      if(ast_id(body) == TK_SEQ)
        instrument_seq(body, line, BODY_BRANCH, true);
      return;
    }

    case TK_MATCH:
    {
      AST_GET_CHILDREN(ast, expr, cases, else_body);
      walk(expr, line);
      walk(cases, line);
      instrument_else(else_body, line);
      return;
    }

    case TK_TRY:
    case TK_TRY_NO_CHECK:
    case TK_RECOVER:
      for(ast_t* c = ast_child(ast); c != NULL; c = ast_sibling(c))
        if(ast_id(c) == TK_SEQ)
          instrument_seq(c, line, BODY_BRANCH, true);
        else
          walk(c, line);
      return;

    default:
      walk_children(ast, line);
  }
}

void pony_plugin_visit_ast(const ast_t* program, pass_opt_t* opt,
  pass_id pass, void* user_data)
{
  (void)user_data;
  if(pass != PASS_SYNTAX)
    return;
  strtab = opt->strtab;
  ast_t* main_module = worlds_find_module(program, "/main.pony");
  ast_t* members = worlds_find_primitive(
    worlds_find_module(program, "/_worlds_lines.pony"),
    "_WorldsLinesTemplates");
  ast_t* line_body = worlds_template(members, "line");
  ast_t* changed_body = worlds_template(members, "changed");
  tpl_last = worlds_template(members, "last");
  tpl_line = line_body != NULL ? ast_child(line_body) : NULL;
  tpl_changed = changed_body != NULL ? ast_child(changed_body) : NULL;
  if(main_module == NULL || tpl_line == NULL || tpl_changed == NULL ||
    tpl_last == NULL)
  {
    // The build falls back to the plain program when this build fails.
    fprintf(stderr, "worlds_lines: main.pony or _worlds_lines.pony is missing\n");
    exit(1);
  }
  walk(main_module, 0);
}
