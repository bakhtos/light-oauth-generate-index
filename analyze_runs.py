import json

with open("LO2v2_index.json", 'r') as f:
    LO2v2 = json.load(f)

durations = {
    "CORRECT": [],
    "CLIENT": [],
    "CODE": [],
    "PKCE": [],
    "REFTOK": [],
    "SERVICE": [],
    "TOKEN": [],
    "USER":[]
}
for run in LO2v2["LO2v2"]:
    for test in run["tests"]:
        if test["test"] == "correct":
            durations["CORRECT"].append(test["duration"])
        elif "pkce" in test["test"]:
            durations["PKCE"].append(test["duration"])
        elif "access_token" in test["test"]:
            durations["TOKEN"].append(test["duration"])
        elif "token" in test["test"]:
            durations["REFTOK"].append(test["duration"])
        elif "client" in test["test"]:
            durations["CLIENT"].append(test["duration"])
        elif "code" in test["test"]:
            durations["CODE"].append(test["duration"])
        elif "service" in test["test"]:
            durations["SERVICE"].append(test["duration"])
        elif "user" in test["test"]:
            durations["USER"].append(test["duration"])

import matplotlib.pyplot as plt

data =[]
legend= []
for k, v in durations.items():
    data.append(v)
    legend.append(k)

plt.figure(figsize=(5.7,3.7))
plt.boxplot(data)
plt.xticks(range(1, len(legend)+1), legend)
plt.ylim([0,200])
plt.yticks(range(0,201, 20), range(0,201,20))
plt.xlabel("Test type")
plt.ylabel("Duration, s")

plt.tight_layout()
plt.savefig("duration.pdf")