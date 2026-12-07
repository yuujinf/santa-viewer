# Generate a spec json file from either
# - a project directory containing a list of directories in the format 00-name
# - a file consisting of ordered names

import csv
import sys
import os
from stat import *
import json

SANTA_YEARS = ["2022", "2023", "2024", "S 2025", "2025", "S 2026"]
SOCIALS = [
    "Twitter/X",
    "Bluesky",
    "Pixiv",
    "DeviantART",
    "Eka's Portal",
    "Other Social Media Platforms"
]

if __name__ == "__main__":
    project = sys.argv[1]
    spec = {
        'participants': {},
        'bgMode': 'wrap',
    }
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
                    "fancyName": row["Name"],
                    "previousSantas": {},
                    "socials": {}
                }
                for santa_year in SANTA_YEARS:
                    if row[santa_year] != "":
                        entry["previousSantas"][santa_year] = row[santa_year].split(", ")

                for social in SOCIALS:
                    if row[social] != "":
                        entry["socials"][social] = row[social]
                spec["participants"][row["Simple Name"]] = entry
            print(json.dumps(spec, sort_keys=True, indent=4))

    else:
        raise Exception("Invalid file")
