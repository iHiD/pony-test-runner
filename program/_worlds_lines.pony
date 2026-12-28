use "lib:worlds_lines"
use @worlds_line[None](line: USize)
use @worlds_tracing[Bool]()
use @worlds_changed[None](line: USize, name: Pointer[U8] tag, name_size: USize,
  value: Pointer[U8] tag, value_size: USize)

primitive _WorldsLinesTemplates
  """
  The build's plugin (plugin/worlds_lines.c) copies these bodies into
  main.pony, and gives each copy the position of the student's statement.
  It renames `placeholder` to the student's variable, and puts the student's
  statement in place of `worldsstmt`.
  """
  fun line() => _WorldsLines.line(__loc)

  fun changed(placeholder: None) =>
    _WorldsLines.changed(__loc, "placeholder", placeholder)

  fun last(placeholder: None, worldsstmt: None) =>
    let worlds_old = worldsstmt
    _WorldsLines.changed(__loc, "placeholder", placeholder)
    consume worlds_old

primitive _WorldsLines
  fun line(loc: SourceLoc) =>
    @worlds_line(loc.line())

  fun changed[A](loc: SourceLoc, name: String, value: A) =>
    if @worlds_tracing() then
      match _WorldsShow(value)
      | let shown: String =>
        @worlds_changed(loc.line(), name.cpointer(), name.size(),
          shown.cpointer(), shown.size())
      end
    end

primitive _WorldsShow
  """
  Shows a value as it would be written in Pony. A value that isn't a string,
  a number, a Bool, None or an array of those shows as nothing, and its
  change isn't sent.
  """
  fun apply[A](value: A): (String | None) =>
    match value
    | let s: Stringable box =>
      // A String iso matches here and not as a String box, so strings are
      // picked out of the Stringable values.
      match s
      | let text: String box => _quote(text)
      else s.string()
      end
    | let a: ReadSeq[String] box =>
      let out = recover String end
      out.append("[")
      for item in a.values() do
        if out.size() > 1 then out.append("; ") end
        out.append(_quote(item))
      end
      out.append("]")
      consume out
    | let a: ReadSeq[Stringable] box =>
      let out = recover String end
      out.append("[")
      for item in a.values() do
        if out.size() > 1 then out.append("; ") end
        out.append(item.string())
      end
      out.append("]")
      consume out
    end

  fun _quote(s: String box): String =>
    let out = recover String(s.size() + 2) end
    out.push('"')
    for byte in s.values() do
      match byte
      | '"' => out.append("\\\"")
      | '\\' => out.append("\\\\")
      else out.push(byte)
      end
    end
    out.push('"')
    consume out
