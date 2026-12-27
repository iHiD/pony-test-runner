use "files"

use @write[ISize](fd: I32, buffer: Pointer[U8] tag, size: USize)
use @fflush[I32](stream: Pointer[None] tag)
use @usleep[I32](microseconds: U32)
use @_exit[None](status: I32)

class Interop
  """
  Passes each call to the engine over the two named pipes, and waits for the reply.
  It finds the pipes in the program's environment, and opens them with the
  authority of the `Env` it is given.
  """
  let _calls: File
  let _replies: File
  var _unread: String ref = String

  new create(env: Env) =>
    let auth = FileAuth(env.root)
    // `File.open` refuses a pipe, so both pipes are opened for reading and writing.
    _calls = File(FilePath(auth, _Variable(env, "INTEROP_CALLS")))
    _replies = File(FilePath(auth, _Variable(env, "INTEROP_REPLIES")))
    if (_calls.errno() isnt FileOK) or (_replies.errno() isnt FileOK) then
      let message = "INTEROP_CALLS and INTEROP_REPLIES must name the two pipes.\n"
      @write(2, message.cpointer(), message.size())
      @_exit(1)
    end
    _send("program_started\t0\n")

  fun ref exec(
    name: String,
    line: USize,
    args: ReadSeq[String] box = Array[String])
    : String
  =>
    """
    Sends a call with the line of the student's code that made it, and returns
    the reply's value.
    """
    let call = recover ref String end
    call.append(name)
    call.append("\t")
    call.append(line.string())
    for arg in args.values() do
      call.append("\t")
      call.append(arg)
    end
    call.append("\n")
    _send(call)

  fun number(value: String): I64 =>
    """
    Reads the number in a reply.
    """
    try value.i64()? else 0 end

  fun ref _send(call: String box): String =>
    _calls.write(call)

    let reply = _read_line()
    (let status, let value) =
      try
        let tab = reply.find("\t")?
        (reply.substring(0, tab), reply.substring(tab + 1))
      else
        (reply, "")
      end
    if status == "done" then _Stop(0) end
    if status != "ok" then _Stop(1) end
    value

  fun ref _read_line(): String =>
    while true do
      try
        let newline = _unread.find("\n")?
        let line = _unread.substring(0, newline)
        _unread = _unread.substring(newline + 1)
        return consume line
      end
      let chunk = _replies.read(4096)
      if chunk.size() == 0 then _Stop(1) end
      _unread.append(consume chunk)
    end
    ""

primitive _Variable
  fun apply(env: Env, name: String): String =>
    let prefix: String = name + "="
    for variable in env.vars.values() do
      if variable.at(prefix) then
        return variable.substring(prefix.size().isize())
      end
    end
    ""

primitive _Stop
  fun apply(code: I32) =>
    // `env.out` is an actor, so what the program has printed may still be on
    // its way out. The pause gives another scheduler thread time to write it.
    @usleep(5000)
    @fflush(USize(0))
    // The program stops inside the behaviour that made the call, so nothing
    // after the call runs.
    @_exit(code)
