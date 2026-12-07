import sys
import os
from stat import *
import re
import argparse
from collections import defaultdict
from PIL import Image, ImageDraw, ImageFont
import shutil

IMAGES_PER_SUB = 11

VALID_EXTENSIONS = [
    ".png", ".jpg", ".jpeg", ".ogv", ".ogx"
]

NAMES = [
    "maniacalfork"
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
            prog='createDummyPresentation',
            description='Creates a dummy presentation in the given folder.')

    parser.add_argument("presentation_folder")

    args = parser.parse_args()

    path = args.presentation_folder

    is_dir = False

    try:
        stat = os.stat(path)
        ans = input(f"File/directory {path} already exists, remove it? (y/N) ")
        if len(ans) > 0 and ans.lower()[0] == "y":
            if S_ISDIR(stat.st_mode):
                print(f"Removing directory {path}")
                shutil.rmtree(path)
            else:
                print(f"Removing file {path}")
                os.remove(path)
        else:
            exit(0)
    except FileNotFoundError:
        pass

    os.mkdir(path)
    os.mkdir(os.path.join(path, "avatars"))

    j = len(NAMES)-1
    num_length = len(str(len(NAMES)))
    for i in range(len(NAMES)):
        print(f"{i+1:0>{num_length}}-{NAMES[j]}")

        gift_dir_name = f"{i+1:0>{num_length}}-{NAMES[j]}"
        os.mkdir(os.path.join(path, gift_dir_name))

        av = Image.new("RGBA", (200, 200), color=(255,255,255,255))
        av_d = ImageDraw.Draw(av)
        av_d.text((10, 10), f"avatar {NAMES[i]}", fill=(0, 0, 0, 255))
        av.save(os.path.join(path, "avatars", f"{NAMES[i]}.png"))
        
        for im_index in range(IMAGES_PER_SUB):
            im_per_sub_length = len(str(IMAGES_PER_SUB))
            gift_name = f"{NAMES[i]}-{im_index+1:0>{im_per_sub_length}}-char.png"
            im = Image.new("RGBA", (200, 200), color=(255,255,255,255))

            d = ImageDraw.Draw(im)
            d.text((10, 10), f"for {NAMES[j]}", fill=(0,0,0,255))
            d.text((10, 60), f"from {NAMES[i]}", fill=(0,0,0,255))
            d.text((10, 100), f"{im_index}", fill=(0,0,0,255))

            im.save(os.path.join(path, gift_dir_name, gift_name))
        j = i

