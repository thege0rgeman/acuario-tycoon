"""Simulación v2: las salas piden dinero + Atractivo mínimo (como los requisitos del original).
Jugador: invierte en corales si se amortizan en < PATIENCE min; si no, ahorra para la sala.
Uso: python3 sim2.py [util]
"""
import sys, json

R, TAQ, UPKEEP, INFRA, RECYCLE = 30.0, 0.35, 0.30, 0.35, 0.25
UTIL = float(sys.argv[1]) if len(sys.argv) > 1 else 0.70
PATIENCE = 45.0
TIERS = [("Coral blando", 3, 2.5), ("Cuerno de ciervo", 15, 7), ("Coral cerebro", 80, 18),
         ("Gorgonia abanico", 450, 45), ("Coral de fuego", 2800, 110), ("Coral luminiscente", 18000, 260)]
CORALS = [dict(name=n, att=a, price=float(f"{a*R*pb:.2g}")) for n, a, pb in TIERS]
TIER_UNLOCK = {2: 1, 4: 2, 6: 3, 9: 4, 12: 5}
GROUP_BONUS = [1.0, 1.1, 1.2, 1.3, 1.4, 1.5]
SLOTS_PER_ROOM = 4
N_ROOMS = 15
ROOM_PRICE_MULT = 4.0       # sala = N corales del mejor tier disponible
ROOM_GROWTH = 2.2         # encarece salas dentro del mismo tier
ATT_REQ_FILL = 0.75        # Atractivo pedido = 75 % de llenar las ranuras actuales con el mejor coral


def tier_at(rooms):
    return max([v for r, v in TIER_UNLOCK.items() if r <= rooms], default=0)


def room_reqs():
    reqs = []
    for k in range(2, N_ROOMS + 1):
        t = tier_at(k - 1)
        since = (k - 1) - max([r for r in TIER_UNLOCK if r <= k - 1], default=1)
        cost = CORALS[t]["price"] * ROOM_PRICE_MULT * ROOM_GROWTH ** since
        att = ATT_REQ_FILL * (k - 1) * SLOTS_PER_ROOM * CORALS[t]["att"] * (0.5 if since == 0 else 1)
        reqs.append(dict(room=k, cost=float(f"{cost:.2g}"), att=float(f"{att:.2g}"), coral_tier=t + 1))
    return reqs


def net(att, t):
    return att * R * (UTIL * GROUP_BONUS[t] + (1 - UTIL) * TAQ - UPKEEP)


def simulate(dt=5.0):
    reqs = room_reqs()
    money, tmin, rooms, slots = 500.0, 0.0, 1, []
    log = []
    while rooms < N_ROOMS and tmin < 20000:
        t = tier_at(rooms)
        att = sum(CORALS[i]["att"] for i in slots)
        money += net(att, t) / 60 * dt
        tmin += dt / 60
        rq = reqs[rooms - 1]
        if money >= rq["cost"] and att >= rq["att"]:
            money -= rq["cost"]; rooms += 1
            log.append(dict(room=rooms, minute=round(tmin), hours=round(tmin / 60, 1),
                            income_min=round(net(att, t)), corals=len(slots), att=att))
            continue
        best = CORALS[t]
        cost = best["price"] * (1 + INFRA)
        gain = best["att"] * R * (UTIL * GROUP_BONUS[t] + (1 - UTIL) * TAQ - UPKEEP)
        cap = rooms * SLOTS_PER_ROOM
        if len(slots) >= cap:
            low = min(slots)
            if low == t: continue
            gain -= CORALS[low]["att"] * R * (UTIL * GROUP_BONUS[t] + (1 - UTIL) * TAQ - UPKEEP)
            cost -= CORALS[low]["price"] * RECYCLE
        need_att = att < rq["att"]
        if money >= cost and (need_att or cost / gain < PATIENCE):
            money -= cost
            if len(slots) < cap: slots.append(t)
            else: slots[slots.index(min(slots))] = t
    return reqs, log


if __name__ == "__main__":
    reqs, log = simulate()
    print(json.dumps(dict(corals=CORALS, rooms=reqs), ensure_ascii=False))
    for e in log:
        print(e)
