import sys
import os
from stat import *
import re
import argparse
from collections import defaultdict

VALID_EXTENSIONS = [
    ".png", ".jpg", ".jpeg", ".ogv", ".ogx"
]

NAMES = [
    "maniacalfork",
    "belchwhore",
    "spiritlander",
    "alphavitus",
    "hijinks",
    "iceberg",
    "artisticlamppost",
    "sluglybuns",
    "rem",
    "yuujinf",
    "vivyillust",
    "kirachromova",
    "jayofthedamned",
    "daydada",
    "electrogremlin",
    "seatbeltdraws",
    "saltington",
    "meehow",
    "clinko",
    "lambdaz",
    "erunda",
    "safershawk",
    "oedone",
    "takano",
    "crowbotx",
    "butterblast",
    "natsuumaki",
    "squidfriend",
    "princessofsmut",
    "brick",
    "zyan",
    "tomokotrash",
    "cielgoat",
    "daviel",
    "foobert",
    "caravanofnoobs",
    "juicyjuicy",
    "keroochub",
    "wingstair",
    "jafa",
    "chubilewd",
    "squishmeister",
    "dpmchonks",
    "starinthespace",
    "radicalsquidward",
    "dirtann",
    "mandu",
    "evveses",
    "sargassum",
    "nsfwylft",
    "yummygoods",
    "usagirin",
    "breadguardian",
    "bubblinaf",
    "bighammy9",
    "buttersita",
    "kenchicku",
    "tatters",
    "immerze",
    "purraze",
    "jiazji",
    "bonelord",
    "requinn",
    "kumamomo",
    "nebula27",
    "xikalito",
    "maelstrommin",
    "funkinthetrunk",
    "kageyragey",
    "alphaerasure",
    "rottonluck",
    "hooliganfreak",
    "orristerioso",
    "meatpedal",
    "vallavv",
    "breadmuncha",
    "bws",
    "imosoup",
    "alier",
    "tortugon",
    "joecruely",
    "mxfa7",
    "thanzenn",
    "nagatoast",
    "worthlesschub",
    "orewapika",
    "angellstatic",
    "sernsen",
    "superspoe",
    "spooky",
    "plumppine",
    "ramenwarwok",
    "metrack",
    "tsuyuki",
    "spellsx",
    "itaohs",
    "bludkus",
    "nopercentmilk",
    "nagatomunch",
    "globule",
    "salieri",
    "csabre",
    "53hank",
    "needbiggerarts",
    "poison",
    "misterm",
    "anniechrist",
    "floopynoodles",
    "nyurunyu",
    "meatheaded",
    "volpeartick",
    "sixes",
    "skif",
    "mrloading",
    "hitthat5050",
    "burningcore",
    "precioustimespent",
    "southger",
    "buttybutter",
    "waifudekai",
    "polaris",
    "gyroten",
    "gobb",
    "bulumblebee",
    "remilialover",
    "beetleskull",
    "nepirou",
]

giftFolderRegex = re.compile(r"^(\d+)-(\w+)$")
giftFileRegex = re.compile(r"^(\w+)-")

if __name__ == "__main__":
    parser = argparse.ArgumentParser(
            prog='verifyPresentation',
            description='Verifies a given Architecture Secret Santa presentation folder, identifying missing/invalid submissions and avatars.')

    parser.add_argument("presentation_folder")

    args = parser.parse_args()

    path = args.presentation_folder
    if path is None:
        path = input("Please give the path of the project file you wish to verify: ")

    try:
        stat = os.stat(path)
        if not S_ISDIR(stat.st_mode):
            print("Error: path must be a directory")
            exit(0)
    except FileNotFoundError:
            print("Error: file not found")
            exit(0)

    # rxTable[NAME] returns all the participants who gave a gift to NAME.
    rxTable = defaultdict(list)

    # txTable[NAME] returns all the participants that NAME gave a gift to.
    txTable = defaultdict(list)

    gift_paths = [p for p in os.listdir(path) if p != "avatars"]
    gift_paths.sort()

    for i, gift in enumerate(gift_paths):
        giftPath = os.path.join(path,gift)

        try:
            giftStat = os.stat(giftPath)
            if not S_ISDIR(giftStat.st_mode):
                print(f"'{gift}' is not a directory")
                continue
        except Exception as e:
            print(f"Encountered exception in '{gift}': {e}")
            continue

        m = giftFolderRegex.match(gift)

        if m is None:
            print(f"Invalid syntax for gift folder: '{gift}'")

        index, recipient = m.groups()
        if index is None or recipient is None:
            print(f"Invalid syntax for gift folder: '{gift}'")
        if int(index) != i + 1:
            print(f"Invalid index: expected {i+1}, got {index}")
        if recipient not in NAMES:
            print(f"Unknown recipient '{recipient}' in '{gift}'")
        
        try:
            files = os.listdir(os.path.join(path,gift))


            if len(files) == 0:
                print(f"{gift} is empty")
                continue
            sender = None
            for file in files:

                filePath = os.path.join(giftPath, file)
                try:
                    fileStat = os.stat(filePath)
                    if S_ISDIR(fileStat.st_mode):
                        # print(f"'{file}' is a directory, skipping.")
                        continue
                except Exception as e:
                    print(f"Encountered exception in '{file}': {e}")

                _, ext = os.path.splitext(file)
                if ext not in VALID_EXTENSIONS:
                    print(f"Unrecognized extension '{ext}' in '{file}'")

                m = giftFileRegex.match(file)
                if m is None:
                    print(f"Invalid syntax for gift file: '{file}'")

                curSender = m.group(1)

                if curSender is None:
                    print(f"Invalid syntax for gift file: '{file}'")
                if curSender not in NAMES:
                    print(f"Unknown sender '{curSender}' in '{file}'")
                if sender != None and curSender != sender:
                    print(f"Multiple senders: '{sender}' and '{curSender}'")

                sender = curSender
            if sender is not None:
                rxTable[recipient].append(sender)
                txTable[sender].append(recipient)

        except Exception as e:
            print(f"\tEncountered exception: {e} in {gift}")


    try:
        avatar_files = os.listdir(os.path.join(path, "avatars"))
        for name in NAMES:
            found_avatar = False
            for av in avatar_files:
                basename, _ = os.path.splitext(av)
                if name == basename:
                    found_avatar = True
                    break
            if not found_avatar:
                print(f"Missing avatar: {name}")
    except Exception as e:
        print(f"\tEncountered exception while looking for avatars: {e}")

    for sender, recipients in txTable.items():
        print(f"{sender} > {", ".join(recipients)}")

    noGiftsGiven = []
    noGiftsReceived = []
    for p in NAMES:
        if p not in rxTable:
            noGiftsReceived.append(p)
        if p not in txTable:
            noGiftsGiven.append(p)

    if len(noGiftsGiven) != 0:
        print(f"The following {len(noGiftsGiven)} participants have not sent a gift:")
        for p in noGiftsGiven:
            print(f"- {p}")
    if len(noGiftsReceived) != 0:
        print(f"The following {len(noGiftsReceived)} participants have not received a gift:")
        for p in noGiftsReceived:
            print(f"- {p}")
