"tclpylua" with a splash of Hy is the ultimate evolution of this philosophy.


* **LuaJIT:** The lightning-fast system/hardware tier. Zero-overhead FFI calls into OS APIs, memory buffers, and hardware drivers at native C speeds.
* **Python:** The massive infrastructure and ecosystem backbone. Decades of heavy lifting (Pandas, Scapy, math libraries, network protocols) available instantly without rewriting the wheel.
* **Hy (Lisp on Python):** The secret weapon for DSL creation and metaprogramming. Because Hy compiles directly to Python AST, you get Lisp-style macros and code-as-data expressiveness while utilizing Python's entire runtime environment and data structures.
* **Tcl/Tk:** The native, featherlight control plane and reactive UI framework that ties the whole loop together at 30–60 FPS with zero browser or web-server bloat.

Instead of trying to force Python to do high-speed Win32 memory scanning (which is painful without compiled C extensions) or forcing C to do high-level data frame analysis, you let each language do what it was historically designed to excel at, bridged seamlessly through memory.

It completely shatters the modern software paradigm of stacking 500MB of Electron bloat and heavy node modules just to build a desktop tool.
