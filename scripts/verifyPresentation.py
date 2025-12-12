import sys
import os
from stat import *
import re

NAMES = {
"foreigner",
"tdookus",
"spiritlander",
"pivko",
"squishmeister",
"artisticlamppost",
"kenchicku",
"oedone",
"kirigamium",
"jayofthedamned",
"gobbocks",
"butterblast",
"daydada",
"iceberg",
"seatbelt",
"dipsheet",
"smorepie",
"joecruely",
"safershawk",
"radicalsquidward",
"maniacalfork",
"yuujinf",
"jafa",
"tenmazen",
"yummygoods",
"fof",
"sixes",
"nagatoast",
"nagatomunch",
"hitthat5050",
"chompeek",
"thebreadguardian",
"brick",
"funkinthetrunk",
"orewapika",
"vlacksr",
"chubilewd",
"lambdaz",
"squishyfishy",
"rem",
"globuleart",
"meehow",
"poison",
"hijinks",
"floopynoodles",
"rottonluck",
"natsuumaki",
"natto",
"imosoup",
"usagirin",
"sauteedloin",
"bighammy",
"breadmuncha",
"fefero",
"misterm",
"belchwhore",
"daviel",
"evveses",
"veryfilthything",
"caravanofnoobs",
"53hank",
"feedtrick",
"takamoom",
"tsuyuki",
"nopercentmilk",
"princessofsmut",
"meatpedal",
"burningcore",
"tomokotrash",
"buttybutter",
"fujishino",
"katsutacle",
"requinn",
"bludkus",
"electrogremlin",
"keroochub",
"crowbotx",
"beltbuster",
"bulumblebee",
"kageyragey",
"alphavitus",
"hooliganfreak",
"porfirik",
"toasty54",
"vbone",
"misskatt",
"cjx4",
"polaris",
"wingstair",
"ruzzung",
"cielgoat",
"buttersita",
"tortugon",
"ramenwarwok",
"beetleskull",
"volpeartick",
"kumamomo",
"waifudekai",
"nikoi",
"shadboy1945",
"alliend",
"takanoart",
"massgrave",
"snooptogg",
"csabre",
"mimeticflesh",
"mrloading",
"ekusupanshon",
"skeefs",
"thanzenn",
"anastimafilia",
"spellsx",
"juicyjuicy",
"stygianskies",
"smug",
}

giftFolderRegex = re.compile(r"^(\d+)-(\w+)$")
giftFileRegex = re.compile(r"^(\w+)-")

if __name__ == "__main__":
    path = sys.argv[1]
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

    # rxTable[NAME] gives the person who received NAME's gift.
    rxTable = {}
    # txTable[NAME] gives the person who gave a gift to NAME.
    txTable = {}

    for gift in os.listdir(path):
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
                if ext not in [".png",".jpg",".jpeg",".ogv" ".ogx"]:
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
                rxTable[sender] = recipient
                txTable[recipient] = sender

        except Exception as e:
            print(f"\tEncountered exception: {e} in {gift}")


    noGiftsGiven = []
    noGiftsReceived = []
    for p in NAMES:
        if p not in rxTable:
            noGiftsGiven.append(p)
        if p not in txTable:
            noGiftsReceived.append(p)

    if len(noGiftsGiven) != 0:
        print(f"The following {len(noGiftsGiven)} participants have not sent a gift:")
        for p in noGiftsGiven:
            print(f"- {p}")
    if len(noGiftsReceived) != 0:
        print(f"The following {len(noGiftsReceived)} participants have not received a gift:")
        for p in noGiftsReceived:
            print(f"- {p}")
