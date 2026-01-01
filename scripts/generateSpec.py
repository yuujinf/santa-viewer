# Generate a spec json file from either
# - a project directory containing a list of directories in the format 00-name
# - a file consisting of ordered names

import csv
import sys
import os
from stat import *
import json

if __name__ == "__main__":
    project = sys.argv[1]
    spec = {
        'participants': {},
        'bgMode': 'wrap',
        'radius': 40}
    if project is None:
        raise Exception("Must provide project directory/name file")
    stat = os.stat(project)
    if S_ISDIR(stat.st_mode):
        for ch in os.listdir(project):
            spec["participants"][ch.split("-")[1]] = {
                'fancyName': '',
                'color': 'white',
                'previousSantas': [],
                'socials': {
                    'twitter': '',
                    'bluesky': '',
                    'pixiv': '',
                    'deviantart': '',
                },
            }
        print(json.dumps(spec, sort_keys=True, indent=4))
    elif S_ISREG(stat.st_mode):
        with open(project) as file:
            reader = csv.DictReader(file)
            for i, row in enumerate(reader):
                entry = {
                    "fancyName": row["Fancy Name"],
                    "color": row["Color"].lower(),
                    "previousSantas": [],
                    "socials": {
                        'Twitter': row["Twitter"],
                        'Bluesky': row["Bluesky"],
                        'DeviantArt': row["Deviantart"],
                        'Aryion': row["Eka's Portal"],
                    }
                }
                if row["2022"] == "TRUE":
                    entry["previousSantas"].append("2022")
                if row["2023"] == "TRUE":
                    entry["previousSantas"].append("2023")
                if row["2024"] == "TRUE":
                    entry["previousSantas"].append("2024")
                spec["participants"][row["Simple Name"]] = entry
            print(json.dumps(spec, sort_keys=True, indent=4))

    else:
        raise Exception("Invalid file")
