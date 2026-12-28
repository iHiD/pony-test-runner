use @write[ISize](fd: I32, buffer: Pointer[U8] tag, size: USize)

primitive _WorldsStdoutTemplates
  """
  The build's plugin (plugin/worlds_stdout.c) puts a copy of `out`'s body in
  place of the receiver of each `X.out.print(...)` in main.pony, with the
  position of the print, and puts `X.out` in place of `placeholder`.
  """
  fun out(placeholder: OutStream) => _WorldsStdout(__loc, placeholder)

class _WorldsStdout
  """
  Sends each print on the calls pipe, which the program inherits as fd 9, as
  @stdout_written with the print's line. The text leaves at once, so it stays
  in order with the world's calls. If the pipe isn't open, the text goes to
  the stream as usual.
  """
  let _line: USize
  let _stream: OutStream

  new create(loc: SourceLoc, stream: OutStream) =>
    _line = loc.line()
    _stream = stream

  fun print(data: ByteSeq) =>
    if not _send(data, true) then _stream.print(data) end

  fun write(data: ByteSeq) =>
    if not _send(data, false) then _stream.write(data) end

  fun printv(data: ByteSeqIter) =>
    for bytes in data.values() do print(bytes) end

  fun writev(data: ByteSeqIter) =>
    for bytes in data.values() do write(bytes) end

  fun flush() =>
    _stream.flush()

  fun _send(data: ByteSeq, newline: Bool): Bool =>
    let event = recover String(data.size() + 32) end
    event.append("@stdout_written\t")
    event.append(_line.string())
    event.push('\t')
    let text = match data
    | let s: String => s
    | let a: Array[U8] val => String.from_array(a)
    end
    for byte in text.values() do
      match byte
      | '\t' => event.append("\\t")
      | '\n' => event.append("\\n")
      | '\r' => event.append("\\r")
      | '\\' => event.append("\\\\")
      else event.push(byte)
      end
    end
    if newline then event.append("\\n") end
    event.push('\n')
    @write(9, event.cpointer(), event.size()) == event.size().isize()
