//
//  Injection.swift
//  Copyright © 2026 Theseus.
//

@_exported import Inject
import LevelEditorUI
import LevelEditorUIImpl
import LevelGenerationManager
import LevelGenerationManagerImpl
import LevelLibraryManager
import LevelLibraryManagerImpl

@MainActor
public extension InjectionManager {
    static func registerInjections() {
        InjectionManager.unsafeRegister(LevelGenerationManager.self) { LevelGenerationManagerImpl() }
        InjectionManager.unsafeRegister(LevelLibraryManager.self) { LevelLibraryManagerImpl() }
    }

    static func activateInjections() {
        _ = Inject(LevelGenerationManager.self)
        _ = Inject(LevelLibraryManager.self)
    }
}

@MainActor
public extension BuilderManager {
    static func registerBuilders() {
        BuilderManager.unsafeRegister(LevelWorkspaceScreenBuilder.self) { LevelWorkspaceScreenImpl(builder: $0 as! LevelWorkspaceScreenBuilder) }
    }
}
