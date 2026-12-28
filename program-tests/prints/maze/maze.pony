use "../interop"

class Maze
  """
  The world, which a program makes once from its `Env`.
  Each function's last parameter fills itself in with the place in the code
  that calls it.
  """
  let _interop: Interop

  new create(env: Env) =>
    _interop = Interop(env)

  fun ref move(loc: SourceLoc = __loc) =>
    """
    Moves the character one cell forward.
    """
    _interop.exec("move", loc.line())

  fun ref turn_left(loc: SourceLoc = __loc) =>
    """
    Turns the character 90 degrees to its left.
    """
    _interop.exec("turn_left", loc.line())

  fun ref turn_right(loc: SourceLoc = __loc) =>
    """
    Turns the character 90 degrees to its right.
    """
    _interop.exec("turn_right", loc.line())

  fun ref can_move(loc: SourceLoc = __loc): Bool =>
    """
    Says whether the cell ahead of the character is free.
    """
    _interop.exec("can_move", loc.line()) == "true"

  fun ref can_turn_left(loc: SourceLoc = __loc): Bool =>
    """
    Says whether the cell to the character's left is free.
    """
    _interop.exec("can_turn_left", loc.line()) == "true"

  fun ref can_turn_right(loc: SourceLoc = __loc): Bool =>
    """
    Says whether the cell to the character's right is free.
    """
    _interop.exec("can_turn_right", loc.line()) == "true"
