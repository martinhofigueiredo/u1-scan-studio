"""Does model building run on this PC's graphics card? Trains the model's own networks on a sphere for a few seconds, with
plain PyTorch and with torch.compile (triton). setup.ps1 runs it after installing model building for an AMD card.
    python gpu_test.py                     both, each in its own process (a crash in one does not hide the other)
    python gpu_test.py eager|compiled      one of them (U1_TEST_DEVICE=cpu: without a graphics card)
last line: RESULT compiled (full speed) | RESULT eager (works, slower) | RESULT failed; exit code 0, 2, 1"""
import os, sys, subprocess, time
import amd_windows

def one(mode):
    import torch, gpu, surface_recon as sr
    dev = os.environ.get("U1_TEST_DEVICE") or gpu.DEV
    if dev != "cpu":
        for i in range(torch.cuda.device_count()):
            p = torch.cuda.get_device_properties(i)
            print(f"card {i}: {p.name}, {getattr(p, 'gcnArchName', '')} {p.total_memory / 2**30:.1f} GB" + (" <- used" if i == torch.cuda.current_device() else ""), flush=True)
        if not gpu.OK: raise SystemExit("PyTorch finds no usable graphics card")
    print(f"{mode}: PyTorch {torch.__version__}, Python {sys.version.split()[0]}", flush=True)
    torch.manual_seed(0); lo, hi = torch.full((3,), -1.0), torch.full((3,), 1.0); n = 16384 if dev != "cpu" else 512
    net = sr.SDFNet(lo, hi).to(dev); col = sr.ColorNet(4).to(dev); fnet, fcol = (torch.compile(net), torch.compile(col)) if mode == "compiled" else (net, col)
    opt = torch.optim.Adam([*net.parameters(), *col.parameters()], lr=5e-3); t0 = time.time(); steps, warm = (120, 20) if dev != "cpu" else (60, 5)
    for it in range(steps):
        if it == warm: first = time.time() - t0; t0 = time.time()
        p = torch.rand(n, 3, device=dev) * 2 - 1; r = p.norm(dim=-1, keepdim=True); tgt = r - 0.5
        d, f, g, lap = sr.sdf_fd(fnet, p, 0.02); v = p / r
        c = fcol(p, g, v, v, v, f, torch.zeros(n, 8, device=dev))
        loss = (d - tgt).abs().mean() + 0.02 * ((g.norm(dim=-1) - 1) ** 2).mean() + (c - (p + 1) / 2).abs().mean()
        opt.zero_grad(); loss.backward(); opt.step()
        if it in (0, warm, steps - 1): err = float((d - tgt).detach().abs().mean()); print(f"  step {it}: surface error {err:.4f}", flush=True)
        if it == 0: err0 = err
    ms = (time.time() - t0) / (steps - warm) * 1000
    if not err < err0 / 3: raise SystemExit(f"the network does not learn ({err0:.4f} -> {err:.4f})")
    print(f"  ok: {ms:.1f} ms per step (first {warm} steps: {first:.0f} s)", flush=True)

if __name__ == "__main__":
    if len(sys.argv) > 1: one(sys.argv[1]); sys.exit(0)
    ok = {}; os.environ.update(amd_windows.env()); log = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".tools", "gpu_test.log")
    os.makedirs(os.path.dirname(log), exist_ok=True); open(log, "w").close()
    for m, limit in (("eager", 300), ("compiled", 900)):
        try:
            with open(log, "a") as f: ok[m] = subprocess.run([sys.executable, "-u", os.path.abspath(__file__), m], timeout=limit, stderr=f).returncode == 0
        except subprocess.TimeoutExpired: ok[m] = False; print(f"  {m}: no result after {limit} s", flush=True)
        if not ok[m]:
            err = [l.strip() for l in open(log, errors="replace") if "rror" in l and not l.startswith(" ")]
            print(f"  {m}: does not work here" + (f": {err[0][:200]}" if err else "") + f"\n  details: {os.path.normpath(log)}", flush=True)
        if not ok["eager"]: break
    r = "failed" if not ok["eager"] else "compiled" if ok["compiled"] else "eager"
    print("RESULT", r, flush=True); sys.exit(dict(compiled=0, eager=2, failed=1)[r])
