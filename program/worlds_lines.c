// The line tracer's runtime, linked into a traced program by
// program/_worlds_lines.pony. Pony has no global variables, so the count of
// lines lives here. Each event is one write to the calls pipe, which the
// program inherits as fd 9, so events stay in order with the world's calls.
#include <stdatomic.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define WORLDS_LINE_LIMIT 10000

static atomic_size_t lines_started;

static void send(const char* text, size_t size)
{
  while(size > 0)
  {
    ssize_t written = write(9, text, size);
    if(written <= 0)
      return;
    text += written;
    size -= (size_t)written;
  }
}

// Appends a field to buf with tabs, new lines, carriage returns and
// backslashes escaped. buf has room for 2 * size bytes.
static size_t escape(char* buf, const char* field, size_t size)
{
  size_t n = 0;
  for(size_t i = 0; i < size; i++)
    switch(field[i])
    {
      case '\t': buf[n++] = '\\'; buf[n++] = 't'; break;
      case '\n': buf[n++] = '\\'; buf[n++] = 'n'; break;
      case '\r': buf[n++] = '\\'; buf[n++] = 'r'; break;
      case '\\': buf[n++] = '\\'; buf[n++] = '\\'; break;
      default: buf[n++] = field[i];
    }
  return n;
}

bool worlds_tracing(void)
{
  return atomic_load(&lines_started) <= WORLDS_LINE_LIMIT;
}

void worlds_line(size_t line)
{
  size_t count = atomic_fetch_add(&lines_started, 1) + 1;
  char buf[64];
  if(count <= WORLDS_LINE_LIMIT)
    send(buf, (size_t)snprintf(buf, sizeof buf, "@line_started\t%zu\n", line));
  else if(count == WORLDS_LINE_LIMIT + 1)
    send(buf, (size_t)snprintf(buf, sizeof buf, "@lines_stopped\t%zu\n", line));
}

void worlds_changed(size_t line, const char* name, size_t name_size,
  const char* value, size_t value_size)
{
  char* buf = malloc(64 + 2 * (name_size + value_size));
  if(buf == NULL)
    return;
  size_t n = (size_t)sprintf(buf, "@variable_changed\t%zu\t", line);
  n += escape(buf + n, name, name_size);
  buf[n++] = '\t';
  n += escape(buf + n, value, value_size);
  buf[n++] = '\n';
  send(buf, n);
  free(buf);
}
