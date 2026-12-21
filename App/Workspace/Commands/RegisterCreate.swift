import Foundation

/// Treiber ERSTELLEN (Paket M1)
extension ModelCommands {
    static func registerCreate() {
        register(ExtrudeCommand.self)
        register(RevolveCommand.self)
        register(SweepCommand.self)
        register(LoftCommand.self)
        register(HoleCommand.self)
        register(ThreadCommand.self)
        register(ClosureCommand.self)
        register(BoxGenCommand.self)
        register(BinGenCommand.self)
        register(GrilleGenCommand.self)
        register(GearGenCommand.self)
        register(HingeGenCommand.self)
        register(PipeGenCommand.self)
        register(KnobGenCommand.self)
        register(ClipGenCommand.self)
        register(BoxCommand.self)
        register(CylinderCommand.self)
        register(SphereCommand.self)
        register(TorusCommand.self)
        register(ConeCommand.self)
        register(HelixCommand.self)
        register(ThinExtrudeCommand.self)
        register(FrameCommand.self)
        register(MotionCommand.self)
        register(StressCommand.self)
        register(JointCommand.self)
        register(AssemblyCommand.self)
    }
}
