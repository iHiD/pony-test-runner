use "maze"

actor Main
  new create(env: Env) =>
    let maze = Maze(env)
    maze.move()

// A primitive with the same name as one of the tracer's makes the traced
// build fail, so the build keeps the plain program.
primitive _WorldsLinesTemplates
