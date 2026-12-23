// art/art.py が書く（art/props.py の MODELS）。手で直さない。docs/impl/stage-art.md
// 舞台の 3D の小物。絵（スプライト）はなく、MODELDEF.txt のモデルで描く。マップの物の番号は MAPINFO.txt の
// DoomEdNums。ぶつからず、落ちず、何もしない。

class FC85Prop : Actor
{
	Default
	{
		+NOBLOCKMAP
		+NOGRAVITY
		+NOINTERACTION
		+DONTSPLASH
		+NOTONAUTOMAP
		Radius 4;
		Height 4;
	}
}

class FC85PropBench : FC85Prop
{
	States
	{
	Spawn:
		F8BN A -1;
		Stop;
	}
}

class FC85PropMonitor : FC85Prop
{
	States
	{
	Spawn:
		F8MN A -1;
		Stop;
	}
}

class FC85PropFc85 : FC85Prop
{
	States
	{
	Spawn:
		F8FC A -1;
		Stop;
	}
}

class FC85PropDesk : FC85Prop
{
	States
	{
	Spawn:
		F8DK A -1;
		Stop;
	}
}

class FC85PropDesk2 : FC85Prop
{
	States
	{
	Spawn:
		F8D2 A -1;
		Stop;
	}
}

class FC85PropChair : FC85Prop
{
	States
	{
	Spawn:
		F8CH A -1;
		Stop;
	}
}

class FC85PropCabinet : FC85Prop
{
	States
	{
	Spawn:
		F8CB A -1;
		Stop;
	}
}

class FC85PropRack_a : FC85Prop
{
	States
	{
	Spawn:
		F8RA A -1;
		Stop;
	}
}

class FC85PropRack_b : FC85Prop
{
	States
	{
	Spawn:
		F8RB A -1;
		Stop;
	}
}

class FC85PropPallet : FC85Prop
{
	States
	{
	Spawn:
		F8PL A -1;
		Stop;
	}
}

class FC85PropPallet_load : FC85Prop
{
	States
	{
	Spawn:
		F8PD A -1;
		Stop;
	}
}

class FC85PropScope : FC85Prop
{
	States
	{
	Spawn:
		F8OS A -1;
		Stop;
	}
}

class FC85PropPsu : FC85Prop
{
	States
	{
	Spawn:
		F8PS A -1;
		Stop;
	}
}

class FC85PropChamber : FC85Prop
{
	States
	{
	Spawn:
		F8TC A -1;
		Stop;
	}
}

class FC85PropPartscab : FC85Prop
{
	States
	{
	Spawn:
		F8PC A -1;
		Stop;
	}
}

class FC85PropBookshelf : FC85Prop
{
	States
	{
	Spawn:
		F8BS A -1;
		Stop;
	}
}

class FC85PropIrack : FC85Prop
{
	States
	{
	Spawn:
		F8IR A -1;
		Stop;
	}
}

class FC85PropProjector : FC85Prop
{
	States
	{
	Spawn:
		F8PJ A -1;
		Stop;
	}
}

class FC85PropScreen : FC85Prop
{
	States
	{
	Spawn:
		F8SC A -1;
		Stop;
	}
}

class FC85PropCords_scope : FC85Prop
{
	States
	{
	Spawn:
		F8CS A -1;
		Stop;
	}
}

class FC85PropCords_psu : FC85Prop
{
	States
	{
	Spawn:
		F8CP A -1;
		Stop;
	}
}

class FC85PropCords_psu2 : FC85Prop
{
	States
	{
	Spawn:
		F8C2 A -1;
		Stop;
	}
}

class FC85PropDevsys : FC85Prop
{
	States
	{
	Spawn:
		F8DV A -1;
		Stop;
	}
}

class FC85PropLogican : FC85Prop
{
	States
	{
	Spawn:
		F8LA A -1;
		Stop;
	}
}

class FC85PropIron : FC85Prop
{
	States
	{
	Spawn:
		F8SI A -1;
		Stop;
	}
}

class FC85PropPcb : FC85Prop
{
	States
	{
	Spawn:
		F8PB A -1;
		Stop;
	}
}

class FC85PropPartsbox : FC85Prop
{
	States
	{
	Spawn:
		F8PX A -1;
		Stop;
	}
}

class FC85PropIctube : FC85Prop
{
	States
	{
	Spawn:
		F8IT A -1;
		Stop;
	}
}

class FC85PropTester : FC85Prop
{
	States
	{
	Spawn:
		F8TS A -1;
		Stop;
	}
}

class FC85PropPapers : FC85Prop
{
	States
	{
	Spawn:
		F8PP A -1;
		Stop;
	}
}

class FC85PropBinder : FC85Prop
{
	States
	{
	Spawn:
		F8BD A -1;
		Stop;
	}
}

class FC85PropPhone : FC85Prop
{
	States
	{
	Spawn:
		F8PH A -1;
		Stop;
	}
}

class FC85PropYunomi : FC85Prop
{
	States
	{
	Spawn:
		F8YN A -1;
		Stop;
	}
}

class FC85PropAshtray : FC85Prop
{
	States
	{
	Spawn:
		F8AT A -1;
		Stop;
	}
}

class FC85PropPenstand : FC85Prop
{
	States
	{
	Spawn:
		F8PN A -1;
		Stop;
	}
}

class FC85PropCalc : FC85Prop
{
	States
	{
	Spawn:
		F8CL A -1;
		Stop;
	}
}
