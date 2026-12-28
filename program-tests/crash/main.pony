use "maze"

use @raise[I32](signal: I32)

actor Main
  new create(env: Env) =>
    let maze = Maze(env)
    maze.move()
    // 11 is SIGSEGV.
    @raise(11)
    maze.move()
