import os, pynvim, tempfile
argv = [os.environ.get('NVIM_TEST_BIN', 'nvim'), '-n', '--embed']
if os.environ.get('NVIM_TEST_SSH'): argv = ['ssh', '-T', os.environ['NVIM_TEST_SSH']] + argv
n = pynvim.attach('child', argv=argv)
try:
    n.ui_attach(90, 25, rgb=True)
    n.current.buffer[:] = ['[Lab](https://example.test) and [Code](https://code.test)', 'plain text']
    n.command('setfiletype markdown')
    n.exec_lua('launched={}; vim.system=function(argv,_,cb) table.insert(launched,argv[2]); cb({code=0}) end')
    def screen():
        n.command('redraw')
        return n.exec_lua("local s=''; for c=1,vim.o.columns do s=s..vim.fn.screenstring(1,c) end; return s")
    s=screen()
    assert '[Lab] and [Code]' in s and 'https' not in s,repr(s)
    col=s.index('Code')+1
    n.api.input_mouse('left','press','',0,0,col)
    n.command('redraw')
    n.api.input_mouse('left','release','',0,0,col)
    n.command('redraw')
    assert n.exec_lua('return launched')==['https://code.test'], (n.exec_lua('return launched'), n.current.window.cursor)
    n.current.window.cursor=(1,2)
    n.input('\r'); n.command('redraw')
    assert n.exec_lua('return launched')==['https://code.test','https://example.test']
    n.input(' me'); n.command('redraw')
    s=screen()
    assert '[Lab](https://example.test)' in s and 'https://code' not in s,repr(s)
    n.input(' ma'); n.command('redraw')
    s=screen()
    assert '[Code](https://code.test)' in s,repr(s)
    n.input(' ma'); n.command('redraw')
    s=screen()
    assert '[Lab] and [Code]' in s and 'https' not in s,repr(s)
    n.current.window.cursor=(2,1)
    n.input('\r'); n.command('redraw')
    assert len(n.exec_lua('return launched'))==2
    if n.funcs.has('conceal_compact'):
        n.current.buffer[:] = ['[Robot Vision and Learning](https://rvl.cs.toronto.edu/) · [Lab joining FAQ](https://rvl.cs.toronto.edu/joining)', 'next line']
        n.exec_lua('require("yeyito.markdown_links").refresh()')
        n.ui_try_resize(80,25)
        s=screen()
        assert '[Robot Vision and Learning] · [Lab joining FAQ]' in s,repr(s)
        assert n.api.win_text_height(0,{'start_row':0,'end_row':0})['all']==1
    # :edit! and :bunload keep the buffer number. A new read must not
    # inherit yesterday's conceal ranges or expanded-link positions.
    with tempfile.TemporaryDirectory() as directory:
        path = os.path.join(directory, "reload.md")
        def write_link(label):
            with open(path, "w") as f:
                f.write("[" + label + "](https://reload.test) tail\n")
        write_link("short")
        n.command("edit! " + n.funcs.fnameescape(path))
        buf = n.current.buffer.number
        assert "[short] tail" in screen()
        # A reload reattaches the plugin. Keep the buffer's own overrides,
        # even when the user retained the description of the original map.
        n.exec_lua("""vim.keymap.set("n", "gx", ":echo 1<CR>",
                      { buf = 0, desc = "Open Markdown link" })""")
        write_link("a much longer label")
        n.command("edit!")
        assert n.funcs.maparg("gx", "n") == ":echo 1<CR>"
        s = screen()
        assert "[a much longer label] tail" in s,repr(s)
        n.current.window.cursor=(1,2)
        n.input(' me')
        assert "https://reload.test" in screen()
        n.command("enew")
        n.command("bunload " + str(buf))
        write_link("new")
        n.command("edit " + n.funcs.fnameescape(path))
        s = screen()
        assert n.current.buffer.number == buf and "[new] tail" in s,repr(s)
        n.input("0aMore \x1b")
        s = screen()
        assert "[More new] tail" in s,repr(s)
        assert n.funcs.maparg("gx", "n") == ":echo 1<CR>"
        n.command("set filetype=text")
        s = screen()
        assert "[More new](https://reload.test) tail" in s,repr(s)
        assert not n.exec_lua("return vim.fn.maparg(' me', 'n', false, true).buffer")
        assert n.funcs.maparg("gx", "n") == ":echo 1<CR>"
        assert not n.exec_lua("return vim.fn.maparg('<LeftMouse>', 'n', false, true).buffer")
        n.command("set filetype=markdown")
        assert n.funcs.maparg("gx", "n") == ":echo 1<CR>"
        s = screen()
        assert "[More new] tail" in s,repr(s)
    print('PASS: rendered labels, native visible-width wrapping, mouse, Enter, one/all expansion, non-link Enter')
finally:
    try: n.command('qa!')
    except EOFError: pass
