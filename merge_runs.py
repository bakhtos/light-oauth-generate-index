import os
import json

LO2 = {"LO2v2": []}
for file in sorted(os.listdir("run_json")):
    with open(os.path.join("run_json", file), 'r') as f:
        run_data = json.load(f)
    run = {}
    run["run"] =  run_data["name"]
    run["start"] = run_data["start"]
    run["end"] = run_data["end"]
    run["duration"] = run_data["end"] - run_data["start"]
    run["tests"] = [{"test": test["name"],
                          "start":test["start"],
                          "end": test["end"],
                          "duration": test["end"] - test["start"],
                          "logs": test["logs"],
                          "traces": test["traces"],
                          "metrics": test["metrics"]
                          } for test in run_data["subdirectories"]]
    LO2["LO2v2"].append(run)

with open("LO2v2_index.json", 'w') as f:
    json.dump(LO2, f, indent=4)
