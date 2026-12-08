# src/runtime.py
import tkinter
import importlib
import sys
import os
import textwrap

_tkinter_interp = None
_lua_runtime = None
_hy_ready = False
_env = {}


def _get_tkinter_interp():
    global _tkinter_interp
    if _tkinter_interp is None:
        _tkinter_interp = tkinter.Tcl()
        _register_python_bridges(_tkinter_interp)
        _register_lua_bridges(_tkinter_interp)
        _register_hy_bridges(_tkinter_interp)
        _register_cli_procedures(_tkinter_interp)
    return _tkinter_interp


def get_interp():
    """Return the initialized Tkinter Tcl interpreter instance."""
    return _get_tkinter_interp()


def _get_lua_runtime():
    global _lua_runtime
    if _lua_runtime is None:
        try:
            import lupa.luajit21 as lupa
        except ImportError:
            import lupa
        _lua_runtime = lupa.LuaRuntime(unpack_returned_tuples=True)
        # Ensure current working directory is searchable for require() and ffi.load()
        _lua_runtime.execute("""
            package.path  = "./?.lua;./?/init.lua;" .. package.path
            package.cpath = "./?.dll;" .. package.cpath
        """)
    return _lua_runtime


def _get_hy_runtime():
    global _hy_ready
    if not _hy_ready:
        import hy  # noqa: F401
        _hy_ready = True
    return _env


def _register_python_bridges(interp):
    interp.createcommand("py_exec", _cmd_py_exec)
    interp.createcommand("py_eval", _cmd_py_eval)
    interp.createcommand("py_import", _cmd_py_import)


def _register_lua_bridges(interp):
    interp.createcommand("lua_exec", _cmd_lua_exec)
    interp.createcommand("lua_eval", _cmd_lua_eval)
    interp.createcommand("lua_file", _cmd_lua_file)


def _register_hy_bridges(interp):
    interp.createcommand("hy_exec", _cmd_hy_exec)
    interp.createcommand("hy_eval", _cmd_hy_eval)


def _register_cli_procedures(interp):
    # Native Tcl procedures mirroring standard tclsh terminal utilities
    interp.eval("""
        proc ls {{path "."}} {
            set items [glob -nocomplain -directory $path *]
            set result {}
            foreach item $items {
                lappend result [file tail $item]
            }
            return [join $result "\n"]
        }

        proc cat {filename} {
            set fh [open $filename r]
            set data [read $fh]
            close $fh
            return $data
        }
    """)


def _cmd_py_exec(*args):
    code = " ".join(args)
    try:
        exec(textwrap.dedent(code), _env, _env)
        return ""
    except Exception as e:
        raise RuntimeError(f"py_exec error: {e}")


def _cmd_py_eval(*args):
    code = " ".join(args)
    try:
        res = eval(textwrap.dedent(code), _env, _env)
        return str(res) if res is not None else ""
    except Exception as e:
        raise RuntimeError(f"py_eval error: {e}")


def _cmd_py_import(*args):
    if not args:
        raise RuntimeError("py_import requires a module name")
    mod_name = args[0]
    mod = importlib.import_module(mod_name)
    _env[mod_name] = mod
    return ""


def _cmd_lua_exec(*args):
    code = textwrap.dedent(" ".join(args))
    try:
        lua = _get_lua_runtime()
        res = lua.execute(code)
        return str(res) if res is not None else ""
    except Exception as e:
        raise RuntimeError(f"lua_exec error: {e}")


def _cmd_lua_eval(*args):
    expr = textwrap.dedent(" ".join(args))
    try:
        lua = _get_lua_runtime()
        res = lua.eval(expr)
        return str(res) if res is not None else ""
    except Exception as e:
        raise RuntimeError(f"lua_eval error: {e}")


def _cmd_lua_file(*args):
    if not args:
        raise RuntimeError("lua_file requires a file path")
    filepath = args[0]
    try:
        with open(filepath, "r", encoding="utf-8") as f:
            code = f.read()
        lua = _get_lua_runtime()
        res = lua.execute(code)
        return str(res) if res is not None else ""
    except Exception as e:
        raise RuntimeError(f"lua_file error: {e}")


def _cmd_hy_exec(*args):
    code = textwrap.dedent(" ".join(args)).strip()
    if not code:
        return ""
    try:
        import hy
        ns = _get_hy_runtime()
        for form in hy.read_many(code):
            hy.eval(form, ns, module="__main__")
        return ""
    except Exception as e:
        raise RuntimeError(f"hy_exec error: {e}")


def _cmd_hy_eval(*args):
    expr = textwrap.dedent(" ".join(args)).strip()
    if not expr:
        return ""
    try:
        import hy
        ns = _get_hy_runtime()
        forms = list(hy.read_many(expr))
        res = hy.eval(forms[-1], ns, module="__main__") if forms else None
        return str(res) if res is not None else ""
    except Exception as e:
        raise RuntimeError(f"hy_eval error: {e}")


def execute_tcl(source: str, env: dict = None) -> str:
    if source.startswith("\ufeff"):
        source = source[1:]
    if env is not None:
        _env.update(env)

    interp = get_interp()
    s = source.strip()
    if not s:
        return ""

    try:
        result = interp.eval(s)
        formatted = str(result) if result is not None else ""
        if formatted:
            print(formatted)
        return formatted
    except Exception as e:
        raise RuntimeError(f"tcl evaluation error: '{s}' -> {e}")


def tclpy_banner():
    print("[*] tclpy Native Tcl 8.6.15 Engine Active (Powered by Tkinter).")
    print("[*] Tip: Use py_exec/py_eval, lua_exec/lua_eval, or hy_exec/hy_eval directly.")
    return ""
