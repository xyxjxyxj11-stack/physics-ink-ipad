"""Read-only checks against notes made from WPH15/01 Oct 2025 pp. 30–36.

Run with Python 3.9+. This parses the generator's literal data and never imports
or runs the generator. No network, image processing, or new packages required.
"""
import ast
import collections
import json
import re
from pathlib import Path

BASE = Path(__file__).resolve().parents[1]
SOURCE = BASE / "tools/edexcel.py"
JSON = BASE / "物理板书.swiftpm/Assets/Edexcel.json"


def definitions():
    total = collections.Counter()
    for statement in ast.parse(SOURCE.read_text(encoding="utf8")).body:
        if not isinstance(statement, ast.Expr) or not isinstance(statement.value, ast.Call):
            continue
        call = statement.value
        if getattr(call.func, "id", None) != "add":
            continue
        unit, topic, rows = map(ast.literal_eval, call.args)
        for row in rows.strip().splitlines():
            zh, en, tex, *aliases = map(str.strip, row.split("|"))
            total[unit] += 1
            yield dict(id=f"{unit}-{total[unit]:02d}", unit=unit, topic=topic,
                       zh=zh, en=en, tex=tex, aliases=aliases)


def plain(tex):
    """Discard font markup and spaces, keeping all digits, signs and case."""
    for command in (r"\mathrm", r"\mathcal", r"\,", r"\;", r"\!"):
        tex = tex.replace(command, "")
    tex = re.sub(r"\\([a-zA-Z]+)", lambda m: {
        "Delta":"Δ", "theta":"θ", "phi":"φ", "varepsilon":"ε", "epsilon":"ε",
        "lambda":"λ", "sigma":"σ", "pi":"π", "omega":"ω", "rho":"ρ", "times":"×",
        "langle":"⟨", "rangle":"⟩", "approx":"≈"
    }.get(m[1],m[1]), tex)
    return re.sub(r"[\s{}]", "", tex)


# The data sheet uses e for the electron's signed charge. q_e keeps it
# distinguishable from the positive elementary charge in other equations.
DATA = [
    "g=9.81ms^-2", "k=1.38×10^-23JK^-1", "k=frac14πε_0=8.99×10^9Nm^2C^-2",
    "q_e=-1.60×10^-19C", "m_e=9.11×10^-31kg", "1eV=1.60×10^-19J",
    "G=6.67×10^-11Nm^2kg^-2", "g=9.81Nkg^-1", "ε_0=8.85×10^-12Fm^-1",
    "h=6.63×10^-34Js", "m_p=1.67×10^-27kg", "c=3.00×10^8ms^-1",
    "σ=5.67×10^-8Wm^-2K^-4", "1u=1.66×10^-27kg"
]

# Guard frequent recognition errors such as lower-case L / upper-case i,
# sign loss in energy potentials and a misplaced exponent in SHM.
SPOT = {
    "U1-04":"v^2=u^2+2as", "U1-11":"E_k=frac12mv^2",
    "U1-21":"E=fracσε", "U2-11":"P=I^2R", "U2-12":"P=fracV^2R",
    "U2-14":"R=fracρlA", "U2-16":"I=nqvA", "U2-20":"hf=φ+frac12mv_max^2",
    "U4-10":"F=fracQ_1Q_24πε_0r^2", "U4-13":"V=fracQ4πε_0r",
    "U4-24":"F=Bqvsinθ", "U4-25":"F=BIlsinθ",
    "U4-26":"E=-fracd(Nφ)dt", "U4-27":"r=fracpBQ",
    "U5-03":"pV=NkT", "U5-04":"frac12m⟨c^2⟩=frac32kT",
    "U5-07":"fracdNdt=-λN", "U5-08":"λ=fracln2t_1/2",
    "U5-09":"N=N_0e^-λt", "U5-10":"A=A_0e^-λt",
    "U5-11":"F=-kx", "U5-12":"a=-ω^2x",
    "U5-14":"v=-Aωsinωt", "U5-15":"a=-Aω^2cosωt",
    "U5-23":"V_grav=-fracGmr", "U5-24":"L=σAT^4",
    "U5-25":"λ_maxT=2.898×10^-3mK", "U5-28":"v=H_0d",
    "IG-05":"fracp_1T_1=fracp_2T_2", "IG-09":"fracV_pV_s=fracN_pN_s",
    "IG-10":"V_pI_p=V_sI_s", "UK-05":"V_rms=fracV_0sqrt2",
    "UK-06":"I_rms=fracI_0sqrt2", "UK-07":"pV=frac13Nm⟨c^2⟩",
    "UK-08":"L=4πr^2σT^4"
}
for i, symbol in enumerate("QIV", 18):
    SPOT[f"U4-{i:02d}"] = f"{symbol}={symbol}_0e^-t/RC"
    SPOT[f"U4-{i+3:02d}"] = f"ln{symbol}=ln{symbol}_0-fractRC"


def audit():
    entries = json.loads(JSON.read_text(encoding="utf8"))
    assert entries == list(definitions()), "Catalogue and literal source disagree"
    index = {row["id"]:row for row in entries}
    assert len(index) == len(entries)
    units = collections.Counter(row["unit"] for row in entries)
    for unit, count in {"U1":23,"U2":21,"U4":28,"U5":28,"DATA":14}.items():
        assert units[unit] >= count, (unit,units[unit])
    for row in entries:
        texts = [row["tex"]] + row["aliases"]
        assert all([row["zh"],row["en"],row["topic"]]) and len(texts)==len(set(texts)), row["id"]
        for candidate in texts:
            assert candidate and "�" not in candidate, row["id"]
            assert not any(ord(c)<32 for c in candidate), (row["id"],candidate)
            depth=0
            for c in candidate:
                depth+=(c=="{")-(c=="}")
                assert depth>=0,(row["id"],candidate)
            assert depth==0,(row["id"],candidate)
    for n, expected in enumerate(DATA,1):
        actual=plain(index[f"DATA-{n:02d}"]["tex"])
        assert actual==expected or (n==4 and actual==expected.replace("q_e","e")), (n,expected,actual)
    for uid, expected in SPOT.items():
        actual=plain(index[uid]["tex"])
        assert actual==expected, (uid,expected,actual)
    print(f"{len(entries)} entries, {sum(len(e['aliases']) for e in entries)} aliases, "
          f"{len(DATA)} data rows and {len(SPOT)} high-risk formula checks passed.")


if __name__ == "__main__":
    audit()
